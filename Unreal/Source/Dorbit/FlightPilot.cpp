#include "FlightPilot.h"

#include "FlightSector.h"
#include "Camera/CameraTypes.h"
#include "Components/SphereComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "Engine/StaticMesh.h"
#include "Engine/World.h"
#include "EngineUtils.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/PlayerInput.h"
#include "InputCoreTypes.h"

void FWaymarkDrive::Step(float Seconds, const FVector& Thrust, bool bShift)
{
    const FVector Command = Thrust.GetClampedToMaxSize(1.0);
    if (Energy >= 15.f) bRecharging = false;
    bBoost = bShift && Command.SizeSquared() > 0.01 && !bRecharging && Energy > 0.f;
    Energy = FMath::Clamp(Energy + (bBoost ? -28.f : 18.f) * Seconds, 0.f, 100.f);
    if (Energy == 0.f) bRecharging = true;
    const FVector Desired = Command * (bBoost ? 8300.0 : 4100.0);
    const double Rate = FVector::DotProduct(Velocity, Desired) < 0.0 ? 8000.0 :
        (Desired.SizeSquared() < Velocity.SizeSquared() ? 6000.0 : 4000.0);
    // Reversal can shed old momentum faster, but gaining speed always costs thrust.
    const FVector Next = Velocity + (Desired - Velocity).GetClampedToMaxSize(Rate * Seconds);
    Velocity = Next.GetClampedToMaxSize(Velocity.Size() + 4000.0 * Seconds);
}

bool FSentinelCombat::Step(float Seconds, const FVector& Offset, const FVector& Forward, bool bClear)
{
    if (Respawn > 0.f)
    {
        Respawn = FMath::Max(0.f, Respawn - Seconds);
        if (Respawn == 0.f)
        {
            Shield = MaxShield;
            Hull = MaxHull;
        }
        return false;
    }

    SinceHit += Seconds;
    if (SinceHit > 6.f)
    {
        const float Recovery = FMath::Min(Seconds, SinceHit - 6.f);
        Shield = FMath::Min(MaxShield, Shield + MaxShield * Recovery / 12.f);
    }

    // Use the same verdict for damage and HUD feedback. Keep the lock across turns.
    if (!bSelected) Laser = EFlightLaser::Idle;
    else if (!bAuto) Laser = EFlightLaser::Ready;
    else if (Offset.SizeSquared() > FMath::Square(31000.0)) Laser = EFlightLaser::Range;
    else if (Offset.SizeSquared() < FMath::Square(600.0)) Laser = EFlightLaser::TooClose;
    else if (FVector::DotProduct(Offset.GetSafeNormal(), Forward) < 0.25) Laser = EFlightLaser::Arc;
    else if (!bClear) Laser = EFlightLaser::Blocked;
    else Laser = EFlightLaser::Firing;

    if (Reload > 0.f) Reload -= Seconds;
    if (Laser != EFlightLaser::Firing)
    {
        Reload = FMath::Max(Reload, 0.f);
        return false;
    }
    if (Reload > 0.f)
    {
        return false;
    }

    Reload = FMath::Max(0.f, Reload + 0.42f);
    SinceHit = 0.f;
    constexpr float Damage = 4.f * 65.f * 2.f; // Four Tern I lasers, Pulse II.
    const float Absorbed = FMath::Min(Shield, Damage);
    bShieldHit = Absorbed > 0.f;
    Shield -= Absorbed;
    Hull = FMath::Max(0.f, Hull - (Damage - Absorbed));
    if (Hull == 0.f)
    {
        ++Kills;
        bSelected = false;
        bAuto = false;
        Laser = EFlightLaser::Idle;
        Reload = 0.f;
        Respawn = 12.f;
    }
    return true;
}

AFlightPilot::AFlightPilot()
{
    PrimaryActorTick.bCanEverTick = true;
    bUseControllerRotationYaw = false;
    bUseControllerRotationPitch = false;
    bUseControllerRotationRoll = false;
    USphereComponent* Body = CreateDefaultSubobject<USphereComponent>(TEXT("Body"));
    SetRootComponent(Body);
    Body->InitSphereRadius(220.f);
    Body->SetCollisionProfileName(TEXT("Pawn"));
    Body->SetGenerateOverlapEvents(false);
    HullMesh = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("Waymark"));
    HullMesh->SetupAttachment(Body);
    HullMesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
}

void AFlightPilot::BeginPlay()
{
    Super::BeginPlay();
    // The editor import commandlet creates this asset after module startup.
    HullMesh->SetStaticMesh(LoadObject<UStaticMesh>(nullptr, TEXT("/Game/Trial/Waymark.Waymark")));
    ResetFlight();
}

void AFlightPilot::FindSector()
{
    if (!Sector.IsValid())
    {
        TActorIterator<AFlightSector> It(GetWorld());
        if (It && It->HasActorBegunPlay())
        {
            Sector = *It;
            Sector->SetTargetVisible(Combat.Respawn == 0.f);
            AddTickPrerequisiteActor(*It);
        }
    }
}

void AFlightPilot::ResetFlight()
{
    SetActorLocationAndRotation(FVector::ZeroVector, FRotator::ZeroRotator, false, nullptr, ETeleportType::TeleportPhysics);
    Drive = FWaymarkDrive();
    Combat = FSentinelCombat();
    PendingLook = FVector2D::ZeroVector;
    bInspect = false;
    bHideHUD = false;
    HullMesh->SetRelativeRotation(FRotator::ZeroRotator);
    VerticalFov = 65.f;
    FindSector();
    if (Sector.IsValid())
    {
        Sector->SetTargetVisible(true);
        Sector->SetDrive(HullMesh->GetComponentTransform(), 0.f, false);
    }
}

void AFlightPilot::SelectTarget()
{
    FindSector();
    if (Sector.IsValid() && Combat.Respawn == 0.f)
    {
        Combat.bSelected = true;
    }
}

void AFlightPilot::ToggleFire()
{
    if (Combat.bSelected)
    {
        Combat.bAuto = !Combat.bAuto;
    }
}

bool AFlightPilot::ClearSight(const FVector& Start, const FVector& End) const
{
    return !GetWorld()->LineTraceTestByChannel(Start, End, ECC_Visibility,
        FCollisionQueryParams(SCENE_QUERY_STAT(FlightSight), false, this));
}

bool AFlightPilot::ProjectContact(APlayerController& PC, FVector2D& Screen, float& Radius) const
{
    if (!Sector.IsValid() || Combat.Respawn > 0.f)
    {
        return false;
    }
    int32 Width, Height;
    PC.GetViewportSize(Width, Height);
    const FVector Target = Sector->TargetPosition();
    if (!PC.ProjectWorldLocationToScreen(Target, Screen, true) ||
        Screen.X < 0 || Screen.X >= Width || Screen.Y < 0 || Screen.Y >= Height)
    {
        return false;
    }
    FVector Eye;
    FRotator View;
    PC.GetPlayerViewPoint(Eye, View);
    const double Depth = FMath::Max(1.0, FVector::DotProduct(Target - Eye, View.Vector()));
    const double FocalLength = 0.5 * Height / FMath::Tan(FMath::DegreesToRadians(Lens() * 0.5f));
    Radius = FMath::Clamp(375.0 * FocalLength / Depth, 12.0, Height * 0.25);
    return ClearSight(Eye, Target);
}

void AFlightPilot::PollInput(APlayerController& PC, float Seconds)
{
    const bool bDrag = PC.IsInputKeyDown(EKeys::RightMouseButton);
    if (MouseOwner.Get() != &PC || bSteering != bDrag)
    {
        MouseOwner = &PC;
        bSteering = bDrag;
        if (bDrag)
        {
            PC.GetMousePosition(Cursor.X, Cursor.Y);
            PC.SetShowMouseCursor(false);
            PC.SetInputMode(FInputModeGameOnly());
        }
        else
        {
            FInputModeGameAndUI Mode;
            Mode.SetHideCursorDuringCapture(false);
            Mode.SetLockMouseToViewportBehavior(EMouseLockMode::LockOnCapture);
            PC.SetInputMode(Mode);
            PC.SetShowMouseCursor(true);
            if (!Cursor.IsZero())
            {
                PC.SetMouseLocation(FMath::RoundToInt(Cursor.X), FMath::RoundToInt(Cursor.Y));
            }
        }
    }
    else if (bDrag && PC.PlayerInput)
    {
        // Raw deltas avoid applying the project's mouse-axis sensitivity a second time.
        const double DegreesPerCount = FMath::RadiansToDegrees(0.003);
        PendingLook.X += PC.PlayerInput->GetRawKeyValue(EKeys::MouseX) * DegreesPerCount;
        PendingLook.Y += PC.PlayerInput->GetRawKeyValue(EKeys::MouseY) * DegreesPerCount;
    }

    if (PC.WasInputKeyJustPressed(EKeys::H)) bHideHUD = !bHideHUD;
    if (PC.WasInputKeyJustPressed(EKeys::C))
    {
        bInspect = !bInspect;
        OrbitYaw = 28.f;
    }
    if (bDrag) bInspect = false;
    if (bInspect) OrbitYaw = FMath::Fmod(OrbitYaw + 15.f * Seconds, 360.f);
    if (PC.WasInputKeyJustPressed(EKeys::R))
    {
        ResetFlight();
        return;
    }
    const bool bTab = PC.WasInputKeyJustPressed(EKeys::Tab);
    const bool bClick = !bDrag && PC.WasInputKeyJustPressed(EKeys::LeftMouseButton);
    FVector2D Screen, Mouse;
    float Radius;
    if ((bTab || bClick) && ProjectContact(PC, Screen, Radius) &&
        (bTab || (PC.GetMousePosition(Mouse.X, Mouse.Y) && FVector2D::Distance(Mouse, Screen) <= Radius)))
    {
        SelectTarget();
    }
    if (PC.WasInputKeyJustPressed(EKeys::SpaceBar)) ToggleFire();

    FRotator Facing = GetActorRotation();
    const double Limit = FMath::RadiansToDegrees(1.48);
    PendingLook.Y = FMath::Clamp(Facing.Pitch + PendingLook.Y, -Limit, Limit) - Facing.Pitch;
    const FVector2D Turn = PendingLook * (1.0 - FMath::Exp(-Seconds / 0.065));
    PendingLook -= Turn;
    Facing.Yaw += Turn.X;
    Facing.Pitch += Turn.Y;
    Facing.Roll = 0.0;
    SetActorRotation(Facing);

    const FVector Input = FVector(
        PC.IsInputKeyDown(EKeys::W) - PC.IsInputKeyDown(EKeys::S),
        PC.IsInputKeyDown(EKeys::D) - PC.IsInputKeyDown(EKeys::A),
        PC.IsInputKeyDown(EKeys::E) - PC.IsInputKeyDown(EKeys::Q)).GetClampedToMaxSize(1.0);
    Drive.Step(Seconds, Facing.RotateVector(Input), PC.IsInputKeyDown(EKeys::LeftShift) || PC.IsInputKeyDown(EKeys::RightShift));
    const double Bank = FMath::FInterpTo(HullMesh->GetRelativeRotation().Roll, Input.Y * FMath::RadiansToDegrees(0.23), Seconds, 5.0);
    HullMesh->SetRelativeRotation(FRotator(0, 0, Bank));
    VerticalFov = FMath::FInterpTo(VerticalFov, Drive.bBoost ? 73.f : 65.f, Seconds, 3.f);
    MoveHull(Seconds);
    if (Sector.IsValid())
    {
        Sector->SetDrive(HullMesh->GetComponentTransform(), Input.Size(), Drive.bBoost);
    }
}

void AFlightPilot::MoveHull(float Seconds)
{
    // Slide along the first obstacle, then sweep the remainder against corners.
    for (int32 Pass = 0; Pass < 2 && !Drive.Velocity.IsNearlyZero(); ++Pass)
    {
        FHitResult Hit;
        AddActorWorldOffset(Drive.Velocity * Seconds, true, &Hit);
        if (!Hit.bBlockingHit) break;
        Drive.Velocity = FVector::VectorPlaneProject(Drive.Velocity, Hit.Normal);
        Seconds *= 1.f - Hit.Time;
    }
}

void AFlightPilot::UpdateCombat(float Seconds)
{
    const FVector Start = GetActorLocation();
    const FVector End = Sector->TargetPosition();
    const bool bWasDead = Combat.Respawn > 0.f;
    // Start just inside the nose so the hull occludes the beam's near cap.
    const FVector Muzzle = Start + GetActorForwardVector() * 70.0;
    const bool bClear = Combat.bAuto && ClearSight(Start, End) && ClearSight(Muzzle, End);
    if (Combat.Step(Seconds, End - Start, GetActorForwardVector(), bClear))
    {
        const bool bKilled = Combat.Hull == 0.f;
        Sector->FireLaser(Muzzle, End, Combat.bShieldHit, bKilled);
        if (bKilled) Sector->SetTargetVisible(false);
    }
    else if (bWasDead && Combat.Respawn == 0.f)
    {
        Sector->SetTargetVisible(true);
    }
    Sector->TrackLaser(Muzzle);
}

void AFlightPilot::Tick(float DeltaSeconds)
{
    Super::Tick(DeltaSeconds);
    FindSector();
    if (APlayerController* PC = Cast<APlayerController>(GetController()); PC && PC->IsLocalController())
    {
        PollInput(*PC, DeltaSeconds);
    }
    if (Sector.IsValid())
    {
        UpdateCombat(DeltaSeconds);
    }
}

void AFlightPilot::CalcCamera(float DeltaTime, FMinimalViewInfo& OutResult)
{
    const FVector Origin = GetActorLocation();
    const FRotator Facing = GetActorRotation();
    OutResult.Rotation = Facing + FRotator(FMath::RadiansToDegrees(-0.12), 0, 0);
    if (bInspect) OutResult.Rotation = Facing + FRotator(-17, OrbitYaw, 0);
    const FVector Pivot = bInspect ? Origin : Origin + Facing.RotateVector(FVector(0, -119, 252));
    const FVector Desired = Pivot - OutResult.Rotation.Vector() * (bInspect ? 870.0 : 1060.0);
    FHitResult Hit;
    const bool bObstructed = GetWorld()->SweepSingleByChannel(Hit, Origin, Desired, FQuat::Identity,
        ECC_Visibility, FCollisionShape::MakeSphere(50.f), FCollisionQueryParams(SCENE_QUERY_STAT(ChaseCamera), false, this));
    OutResult.Location = bObstructed ? Hit.Location : Desired;

    // Unreal stores a horizontal FOV. Convert the vertical lens for the actual viewport.
    int32 Width = 0, Height = 0;
    if (APlayerController* PC = Cast<APlayerController>(GetController()))
    {
        PC->GetViewportSize(Width, Height);
    }
    OutResult.AspectRatio = Width > 0 && Height > 0 ? float(Width) / Height : 16.f / 9.f;
    OutResult.AspectRatioAxisConstraint = AspectRatio_MaintainXFOV;
    OutResult.bConstrainAspectRatio = false;
    OutResult.FOV = FMath::RadiansToDegrees(2.f * FMath::Atan(OutResult.AspectRatio * FMath::Tan(FMath::DegreesToRadians(Lens() * 0.5f))));
}

void AFlightHUD::DrawHUD()
{
    Super::DrawHUD();
    APlayerController* PC = GetOwningPlayerController();
    const AFlightPilot* Pilot = PC ? Cast<AFlightPilot>(PC->GetPawn()) : nullptr;
    if (!Canvas || !Pilot || Pilot->bHideHUD || !Pilot->Sector.IsValid()) return;

    const float Scale = FMath::Min(Canvas->SizeX / 1280.f, Canvas->SizeY / 720.f);
    if (Scale <= 0.f) return;
    const float W = Canvas->SizeX / Scale;
    const float H = Canvas->SizeY / Scale;
    const FLinearColor White(0.82f, 0.93f, 1.f);
    const FLinearColor Ice(0.13f, 0.78f, 1.f);
    const FLinearColor Amber(1.f, 0.46f, 0.16f);
    const FLinearColor Back(0.004f, 0.012f, 0.025f, 0.82f);
    const FLinearColor Track(0.06f, 0.12f, 0.17f);
    UFont* Font = GEngine->GetMediumFont();
    const auto Label = [&](const FString& Text, float X, float Y, FLinearColor Color, float Size = 1.f)
    {
        DrawText(Text, Color, X * Scale, Y * Scale, Font, Size * Scale, false);
    };
    const auto Box = [&](float X, float Y, float Width, float Height, FLinearColor Color)
    {
        DrawRect(Color, X * Scale, Y * Scale, Width * Scale, Height * Scale);
    };
    const auto Meter = [&](float X, float Y, float Width, float Fraction, FLinearColor Color)
    {
        Box(X, Y, Width, 4.f, Track);
        Box(X, Y, Width * Fraction, 4.f, Color);
    };

    const FSentinelCombat& Combat = Pilot->Combat;
    const FVector Target = Pilot->Sector->TargetPosition();
    const int32 Metres = FMath::RoundToInt(FVector::Distance(Target, Pilot->GetActorLocation()) * 0.01);
    Box(24, H - 109, 228, 65, Back);
    Label(FString::Printf(TEXT("%02.0f m/s"), Pilot->SpeedMetres()), 39, H - 103, White, 1.4f);
    Label(Pilot->Drive.bBoost ? TEXT("BOOST") : TEXT("WAYMARK"), 156, H - 98, Ice);
    Meter(40, H - 62, 135, Pilot->Drive.Energy * 0.01f, Ice);
    Label(FString::Printf(TEXT("%.0f%%"), Pilot->Drive.Energy), 191, H - 71, Ice);
    Box(24, H - 39, 421, 27, Back);
    Box(W - 265, H - 39, 241, 27, Back);
    Label(TEXT("WASD  Thrust      Q / E  Down / up      Shift  Boost      RMB  Steer"), 32, H - 34, White);
    Label(TEXT("C  Orbit      R  Reset      H  HUD"), W - 253, H - 34, White);

    const float X = W - 303;
    if (Combat.Respawn > 0.f)
    {
        Box(X, H - 109, 279, 65, Back);
        Label(TEXT("SENTINEL DESTROYED"), X + 16, H - 99, Amber);
        Label(FString::Printf(TEXT("Next contact in %d s     Kills  %d"), FMath::CeilToInt(Combat.Respawn), Combat.Kills),
            X + 16, H - 75, White);
        return;
    }

    const FString Contact = FString::Printf(TEXT("SENTINEL    %d m"), Metres);
    FVector2D Screen;
    float Radius;
    const bool bVisible = Pilot->ProjectContact(*PC, Screen, Radius);
    if (bVisible)
    {
        const float CX = Screen.X / Scale;
        const float CY = Screen.Y / Scale;
        const float R = Radius / Scale + (Combat.bSelected ? 10.f : 4.f);
        const float Arm = Combat.bSelected ? 10.f : 6.f;
        for (int32 DX : {-1, 1})
        {
            for (int32 DY : {-1, 1})
            {
                Box(CX + DX * R - (DX > 0 ? Arm : 0), CY + DY * R, Arm, 2, Amber);
                Box(CX + DX * R, CY + DY * R - (DY > 0 ? Arm : 0), 2, Arm, Amber);
            }
        }
        if (!Combat.bSelected)
        {
            const float Left = FMath::Clamp(CX - 81.f, 4.f, W - 166.f);
            const float Top = CY > R + 32.f ? CY - R - 29.f : CY + R + 6.f;
            Box(Left, Top, 162, 23, Back);
            Label(Contact, Left + 9, Top + 3, Amber);
        }
    }
    else
    {
        // A small bearing cue keeps the only contact findable after a fly-by.
        FVector Eye;
        FRotator View;
        PC->GetPlayerViewPoint(Eye, View);
        const FVector Local = View.UnrotateVector(Target - Eye);
        FVector2D Dir(Local.Y, -Local.Z);
        if (!Dir.Normalize()) Dir = FVector2D(1, 0);
        const FVector2D Tip(W * 0.5 + Dir.X * (W * 0.5 - 45), H * 0.5 + Dir.Y * (H * 0.5 - 132));
        for (int32 Side : {-1, 1})
        {
            const FVector2D Tail = Tip - Dir * 13.0 + FVector2D(-Dir.Y, Dir.X) * (Side * 7.0);
            DrawLine(Tip.X * Scale, Tip.Y * Scale, Tail.X * Scale, Tail.Y * Scale, Amber, 2.f * Scale);
        }
    }

    if (!Combat.bSelected)
    {
        Box(X, H - 83, 279, 39, Back);
        Label(bVisible ? TEXT("Tab  or  left click to select") : TEXT("Turn toward contact"), X + 16, H - 72, White);
        return;
    }

    const TCHAR* Status = TEXT("Space   Auto fire off");
    switch (Combat.Laser)
    {
    case EFlightLaser::Firing:   Status = TEXT("Space   Auto fire on"); break;
    case EFlightLaser::Range:    Status = TEXT("Out of range   /   310 m"); break;
    case EFlightLaser::Arc:      Status = TEXT("Turn toward target"); break;
    case EFlightLaser::Blocked:  Status = TEXT("Line of sight blocked"); break;
    case EFlightLaser::TooClose: Status = TEXT("Too close"); break;
    default: break;
    }
    Box(X, H - 153, 279, 109, Back);
    Label(Contact, X + 16, H - 145, Amber, 1.12f);
    Label(TEXT("Shield"), X + 16, H - 119, Ice);
    Label(TEXT("Hull"), X + 16, H - 99, White);
    Meter(X + 74, H - 111, 130, Combat.Shield / Combat.MaxShield, Ice);
    Meter(X + 74, H - 91, 130, Combat.Hull / Combat.MaxHull, White);
    Label(FString::Printf(TEXT("%.0f"), Combat.Shield), X + 218, H - 119, Ice);
    Label(FString::Printf(TEXT("%.0f"), Combat.Hull), X + 218, H - 99, White);
    Label(Status, X + 16, H - 72, Combat.Laser == EFlightLaser::Firing ? Ice : White);
}
