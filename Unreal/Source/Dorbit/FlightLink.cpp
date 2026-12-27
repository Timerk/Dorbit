#include "FlightLink.h"

#include "FlightPilot.h"
#include "Components/StaticMeshComponent.h"
#include "GameFramework/PlayerController.h"
#include "HAL/FileManager.h"
#include "IPAddress.h"
#include "Misc/CommandLine.h"
#include "UnrealClient.h"

DEFINE_LOG_CATEGORY_STATIC(LogFlightLink, Log, All);

FFlightLink::FFlightLink(const FString& InEndpoint) : Endpoint(InEndpoint)
{
    bPairTest = FParse::Param(FCommandLine::Get(), TEXT("DorbitPairTest"));
    if (bPairTest)
    {
        FParse::Value(FCommandLine::Get(), TEXT("PairCapture="), Capture);
        FParse::Value(FCommandLine::Get(), TEXT("PartnerImage="), PartnerCapture);
    }
}

void FFlightLink::Connect()
{
    ConnectedAt = LastPacket = FPlatformTime::Seconds();
    FString Host, PortText;
    int32 Port = 0;
    ISocketSubsystem* Sockets = ISocketSubsystem::Get(PLATFORM_SOCKETSUBSYSTEM);
    if (!Sockets || !Endpoint.Split(TEXT(":"), &Host, &PortText) || !PortText.IsNumeric() ||
        !LexTryParseString(Port, *PortText) || Port < 1 || Port > 65535)
    {
        UE_LOG(LogFlightLink, Error, TEXT("Use -FlightServer=IPv4:port"));
        Disconnect();
        return;
    }
    TSharedRef<FInternetAddr> Address = Sockets->CreateInternetAddr(FNetworkProtocolTypes::IPv4);
    bool bValid = false;
    Address->SetIp(*Host, bValid);
    Address->SetPort(Port);
    Socket = Sockets->CreateUniqueSocket(NAME_Stream, TEXT("Dorbit flight"), FNetworkProtocolTypes::IPv4);
    if (!bValid || !Socket || !Socket->SetNonBlocking() || !Socket->SetNoDelay() || !Socket->Connect(*Address))
        Disconnect();
}

void FFlightLink::Disconnect()
{
    UE_LOG(LogFlightLink, Warning, TEXT("Flight server connection closed"));
    Socket.Reset();
    for (auto& View : Views)
        if (View.Mesh.IsValid()) View.Mesh->DestroyComponent();
    Pilots = 0;
    if (bPairTest) FPlatformMisc::RequestExit(false);
}

FString FFlightLink::Status() const
{
    if (!WarmupFrames && !Socket) return TEXT("Disconnected    /    Restart to reconnect");
    if (!World.owner) return TEXT("Connecting to flight server");
    return FString::Printf(TEXT("Flight test    /    Pilot %u    /    %d online"), World.owner, Pilots);
}

bool FFlightLink::AcceptSnapshot()
{
    if (Incoming.version != DorbitFlight::Version || !Incoming.owner ||
        (World.owner && Incoming.owner != World.owner)) return false;
    int32 Owners = 0;
    Pilots = 0;
    for (const auto& Ship : Incoming.ships)
    {
        if (!Ship.id) continue;
        if (!FMath::IsFinite(Ship.x) || !FMath::IsFinite(Ship.y) || !FMath::IsFinite(Ship.z) ||
            !FMath::IsFinite(Ship.yaw) || !FMath::IsFinite(Ship.pitch) || !FMath::IsFinite(Ship.energy) ||
            !FMath::IsFinite(Ship.vx) || !FMath::IsFinite(Ship.vy) || !FMath::IsFinite(Ship.vz)) return false;
        ++Pilots;
        if (Ship.id == Incoming.owner) ++Owners;
    }
    if (Owners != 1) return false;
    if (!World.owner) UE_LOG(LogFlightLink, Display, TEXT("Joined as pilot %u"), Incoming.owner);
    World = Incoming;
    return true;
}

bool FFlightLink::Exchange(const DorbitFlight::Input& Command, double Now)
{
    if (!bConnected)
    {
        const auto State = Socket->GetConnectionState();
        if (State == SCS_ConnectionError) return false;
        if (State != SCS_Connected) return Now - ConnectedAt < 15.;
        bConnected = true;
    }
    if (Sent == sizeof(Pending) && Now >= NextSend)
    {
        Pending = Command;
        Sent = 0;
        NextSend = Now + .033;
    }
    if (Sent < int32(sizeof(Pending)) && Socket->Wait(ESocketWaitConditions::WaitForWrite, FTimespan::Zero()))
    {
        int32 Bytes = 0;
        if (!Socket->Send(reinterpret_cast<const uint8*>(&Pending) + Sent, sizeof(Pending) - Sent, Bytes))
            return false;
        Sent += Bytes;
    }
    for (int32 I = 0; I < 16 && Socket->Wait(ESocketWaitConditions::WaitForRead, FTimespan::Zero()); ++I)
    {
        int32 Bytes = 0;
        if (!Socket->Recv(reinterpret_cast<uint8*>(&Incoming) + Received, sizeof(Incoming) - Received, Bytes)
            || Bytes <= 0) return false;
        Received += Bytes;
        if (Received == sizeof(Incoming))
        {
            if (!AcceptSnapshot()) return false;
            Received = 0;
            LastPacket = Now;
        }
    }
    // A long rendering stall can leave valid snapshots queued on the socket.
    return Now - LastPacket <= (World.owner ? 15. : 60.);
}

void FFlightLink::Update(AFlightPilot& Pilot, UStaticMeshComponent& Hull, FWaymarkDrive& Drive,
    FVector Axes, const FRotator& Facing, bool bShift, float Seconds)
{
    // Wait out first-frame graphics setup before the server starts its idle timer.
    if (WarmupFrames > 0)
    {
        if (--WarmupFrames > 0) return;
        Connect();
    }
    if (!Socket) return;
    const double Now = FPlatformTime::Seconds();
    if (bPairTest && !PairPassed && Now - ConnectedAt > 90.)
    {
        UE_LOG(LogFlightLink, Error, TEXT("Timed out waiting for two moving pilots"));
        Disconnect();
        return;
    }
    if (bPairTest)
    {
        // Hold both ships on the pad until both clients have captured the formation.
        const bool bReady = bCaptured && IFileManager::Get().FileSize(*PartnerCapture) > 0;
        Axes = bReady && Pilots == 2 ? FVector::ForwardVector : FVector::ZeroVector;
    }
    DorbitFlight::Input Command;
    Command.forward = int8(Axes.X);
    Command.right = int8(Axes.Y);
    Command.up = int8(Axes.Z);
    Command.boost = bShift;
    Command.yaw = float(FRotator::NormalizeAxis(Facing.Yaw));
    Command.pitch = float(Facing.Pitch);
    if (!Exchange(Command, Now))
    {
        Disconnect();
        Drive = FWaymarkDrive{};
        return;
    }
    // Advance the presentation by at most one server tick between updates.
    const double Age = FMath::Clamp(Now - LastPacket, 0., .05);
    bool bSelfMoved = false, bOtherMoved = false;
    for (int32 I = 0; I < DorbitFlight::Capacity; ++I)
    {
        const auto& Ship = World.ships[I];
        auto& View = Views[I];
        const FVector Target = FVector(Ship.x, Ship.y, Ship.z) + FVector(Ship.vx, Ship.vy, Ship.vz) * Age;
        const bool bNew = View.Id != Ship.id;
        if (bNew)
        {
            if (View.Mesh.IsValid()) View.Mesh->DestroyComponent();
            View = {nullptr, Ship.id, Target};
        }
        if (!Ship.id) continue;
        if (Ship.id == World.owner)
        {
            Drive.Velocity = FVector(Ship.vx, Ship.vy, Ship.vz);
            Drive.Energy = Ship.energy;
            Drive.bBoost = Ship.boost != 0;
            Drive.bRecharging = Ship.recharging != 0;
            Pilot.SetActorLocation(bNew ? Target : FMath::VInterpTo(Pilot.GetActorLocation(), Target, Seconds, 16.f));
            bSelfMoved = Pilot.GetActorLocation().X - View.Start.X > 1500.;
            continue;
        }
        if (bNew)
        {
            auto* Remote = NewObject<UStaticMeshComponent>(&Pilot);
            Remote->SetCollisionEnabled(ECollisionEnabled::NoCollision);
            Remote->SetStaticMesh(Hull.GetStaticMesh());
            Remote->SetWorldLocation(Target);
            Remote->RegisterComponent();
            View.Mesh = Remote;
        }
        if (auto* Remote = View.Mesh.Get())
        {
            Remote->SetWorldLocationAndRotation(FMath::VInterpTo(Remote->GetComponentLocation(), Target, Seconds, 16.f),
                FRotator(Ship.pitch, Ship.yaw, 0.));
            if (bPairTest && Remote->IsRegistered() && Remote->GetStaticMesh())
            {
                const FVector Position = Remote->GetComponentLocation();
                bOtherMoved |= Position.X - View.Start.X > 1500.;
                if (!bCaptured && !bNew && Pilots == 2 && !Capture.IsEmpty())
                {
                    auto* PC = CastChecked<APlayerController>(Pilot.GetController());
                    int32 Width, Height;
                    PC->GetViewportSize(Width, Height);
                    FVector2D Pixel;
                    if (PC->ProjectWorldLocationToScreen(Position, Pixel, true) &&
                        Pixel.X > 0 && Pixel.X < Width && Pixel.Y > 0 && Pixel.Y < Height)
                    {
                        FScreenshotRequest::RequestScreenshot(Capture, false, false);
                        bCaptured = true;
                    }
                }
            }
        }
    }
    if (bPairTest && !PairPassed && bSelfMoved && bOtherMoved)
    {
        UE_LOG(LogFlightLink, Display, TEXT("DORBIT_PAIR_OK pilot=%u pilots=%d"), World.owner, Pilots);
        PairPassed = Now;
    }
    if (PairPassed && Now - PairPassed > 3.) FPlatformMisc::RequestExit(false);
}
