#pragma once

#include "CoreMinimal.h"
#include "FlightCore.h"
#include "SocketSubsystem.h"
#include "Sockets.h"

class AFlightPilot;
class UStaticMeshComponent;
struct FWaymarkDrive;

// Private flight sessions only. All positions, velocities and energy come from the server.
class FFlightLink
{
public:
    explicit FFlightLink(const FString& Endpoint);
    static bool IsWingman();
    static DorbitFlight::Input Follow(const DorbitFlight::Snapshot& State);
    void Update(AFlightPilot& Pilot, UStaticMeshComponent& Hull, FWaymarkDrive& Drive,
        FVector Axes, const FRotator& Facing, bool bShift, float Seconds);
    FString Status() const;

private:
    void Connect();
    bool Exchange(const DorbitFlight::Input& Command, double Now);
    bool AcceptSnapshot();
    void Disconnect();
    struct FShipView
    {
        TWeakObjectPtr<UStaticMeshComponent> Mesh;
        uint32 Id = 0;
        FVector Start = FVector::ZeroVector;
    };
    FShipView Views[DorbitFlight::Capacity];
    FString Endpoint;
    int32 WarmupFrames = 3;
    FUniqueSocket Socket;
    DorbitFlight::Input Pending{};
    DorbitFlight::Snapshot Incoming{}, World{};
    int32 Received = 0;
    int32 Sent = sizeof(Pending);
    double LastPacket = 0;
    double ConnectedAt = 0;
    double NextSend = 0;
    double PairPassed = 0;
    FString Capture;
    int32 SampleFrames = 0;
    bool bCaptured = false;
    bool bConnected = false;
    bool bPairTest = false;
    int32 Pilots = 0;
};
