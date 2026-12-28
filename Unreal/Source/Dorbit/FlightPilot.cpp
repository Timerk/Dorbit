#include "FlightPilot.h"

#include "FlightCore.h"
#include "FlightLink.h"
#include "FlightSector.h"
#include "Camera/CameraTypes.h"
#include "CanvasItem.h"
#include "Components/SphereComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/Canvas.h"
#include "Engine/Font.h"
#include "Engine/StaticMesh.h"
#include "Engine/World.h"
#include "EngineUtils.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/PlayerInput.h"
#include "InputCoreTypes.h"

namespace
{
struct FMapOneWaypoint
{
    const TCHAR* Name;
    FVector GodotMetres;
};

// Local metres from Sector, SectorMaps, HuntingLane, Story and ExpeditionSites.
const FMapOneWaypoint Waypoints[] = {
    {TEXT("Outpost 01"),      FVector(-38, -8, 0)},
    {TEXT("M2 Gate"),         FVector(0, 120, -900)},
    {TEXT("Frigate wreck"),   FVector(196, 18, -742)},
    {TEXT("Approach relay"),  FVector(-220, 30, 440)},
    {TEXT("Aegis Array"),     FVector(1800, 350, -1850)},
    {TEXT("Last boat out"),   FVector(-1280, 340, -1310)},
    {TEXT("Tooth 19"),        FVector(-2730, 540, 220)},
    {TEXT("Sunday service"),  FVector(-1370, -690, 2310)},
    {TEXT("Winter garden"),   FVector(1510, 880, 2050)},
};
}

void FWaymarkDrive::Step(float Seconds, const FVector& Thrust, bool bShift)
{
    const auto Next = DorbitFlight::step(Seconds, {Velocity.X, Velocity.Y, Velocity.Z},
        {Thrust.X, Thrust.Y, Thrust.Z}, bShift, Energy, bBoost, bRecharging);
    Velocity = FVector(Next.x, Next.y, Next.z);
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
    FString Server;
    if (FParse::Value(FCommandLine::Get(), TEXT("FlightServer="), Server))
        Link = MakeShared<FFlightLink>(Server);
    if (FFlightLink::IsWingman()) return;
    // The editor import commandlet creates this asset after module startup.
    HullMesh->SetStaticMesh(LoadObject<UStaticMesh>(nullptr, TEXT("/Game/Trial/Waymark.Waymark")));
    ResetFlight();
}

void AFlightPilot::EndPlay(const EEndPlayReason::Type Reason)
{
    Link.Reset();
    Super::EndPlay(Reason);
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
    Drive = FWaymarkDrive();
    Combat = FSentinelCombat();
    Waypoint = INDEX_NONE;
    bHideHUD = false;
    FindSector();
    TourPose(FVector::ZeroVector, FRotator::ZeroRotator);
    if (Sector.IsValid()) Sector->SetTargetVisible(true);
}

void AFlightPilot::TourPose(const FVector& Location, const FRotator& Facing)
{
    SetActorLocationAndRotation(Location, Facing, false, nullptr, ETeleportType::TeleportPhysics);
    Drive.Velocity = FVector::ZeroVector;
    Drive.bBoost = false;
    PendingLook = FVector2D::ZeroVector;
    bInspect = false;
    OrbitYaw = 0.f;
    Combat.bSelected = false;
    Combat.bAuto = false;
    Combat.Laser = EFlightLaser::Idle;
    bTrackPulse = false;
    HullMesh->SetRelativeRotation(FRotator::ZeroRotator);
    VerticalFov = 65.f;
    if (Sector.IsValid())
    {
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
    // A nonzero projected radius with a failed sight test means cover, not a lost bearing.
    Radius = 0.f;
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
    if (!Link && PC.WasInputKeyJustPressed(EKeys::R))
    {
        ResetFlight();
        return;
    }
    if (!Link && Sector.IsValid())
    {
        static const FKey Stops[] = {EKeys::One, EKeys::Two, EKeys::Three, EKeys::Four, EKeys::Five};
        for (int32 Index = 0; Index < int32(UE_ARRAY_COUNT(Stops)); ++Index)
        {
            if (PC.WasInputKeyJustPressed(Stops[Index]))
            {
                Sector->Visit(this, Index + 1);
                return;
            }
        }
    }
    if (PC.WasInputKeyJustPressed(EKeys::N))
    {
        if (++Waypoint == int32(UE_ARRAY_COUNT(Waypoints))) Waypoint = INDEX_NONE;
    }
    const bool bTab = PC.WasInputKeyJustPressed(EKeys::Tab);
    const bool bClick = !bDrag && PC.WasInputKeyJustPressed(EKeys::LeftMouseButton);
    FVector2D Screen, Mouse;
    float Radius;
    if (!Link && (bTab || bClick) && ProjectContact(PC, Screen, Radius) &&
        (bTab || (PC.GetMousePosition(Mouse.X, Mouse.Y) && FVector2D::Distance(Mouse, Screen) <= Radius)))
    {
        SelectTarget();
    }
    if (!Link && PC.WasInputKeyJustPressed(EKeys::SpaceBar)) ToggleFire();

    FRotator Facing = GetActorRotation();
    const double Limit = FMath::RadiansToDegrees(1.48);
    PendingLook.Y = FMath::Clamp(Facing.Pitch + PendingLook.Y, -Limit, Limit) - Facing.Pitch;
    const FVector2D Turn = PendingLook * (1.0 - FMath::Exp(-Seconds / 0.065));
    PendingLook -= Turn;
    Facing.Yaw += Turn.X;
    Facing.Pitch += Turn.Y;
    Facing.Roll = 0.0;
    SetActorRotation(Facing);

    const FVector Axes(
        PC.IsInputKeyDown(EKeys::W) - PC.IsInputKeyDown(EKeys::S),
        PC.IsInputKeyDown(EKeys::D) - PC.IsInputKeyDown(EKeys::A),
        PC.IsInputKeyDown(EKeys::E) - PC.IsInputKeyDown(EKeys::Q));
    const FVector Input = Axes.GetClampedToMaxSize(1.0);
    const bool bShift = PC.IsInputKeyDown(EKeys::LeftShift) || PC.IsInputKeyDown(EKeys::RightShift);
    if (Link) Link->Update(*this, *HullMesh, Drive, Axes, Facing, bShift, Seconds);
    else Drive.Step(Seconds, Facing.RotateVector(Input), bShift);
    const double Bank = FMath::FInterpTo(HullMesh->GetRelativeRotation().Roll, Input.Y * FMath::RadiansToDegrees(0.23), Seconds, 5.0);
    HullMesh->SetRelativeRotation(FRotator(0, 0, Bank));
    VerticalFov = FMath::FInterpTo(VerticalFov, Drive.bBoost ? 73.f : 65.f, Seconds, 3.f);
    if (!Link) MoveHull(Seconds);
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
        const EFlightImpact Impact = Combat.Impact();
        Sector->FireLaser(Muzzle, End, Impact);
        bTrackPulse = true;
        if (Impact == EFlightImpact::Destruction) Sector->SetTargetVisible(false);
    }
    else if (bWasDead && Combat.Respawn == 0.f)
    {
        Sector->SetTargetVisible(true);
    }
    // Let a pulse already in flight fade at its old position after a tour jump.
    if (bTrackPulse) Sector->TrackLaser(Muzzle, HullMesh->GetRightVector());
}

void AFlightPilot::Tick(float DeltaSeconds)
{
    Super::Tick(DeltaSeconds);
    if (FFlightLink::IsWingman())
    {
        if (Link) Link->Update(*this, *HullMesh, Drive, FVector::ZeroVector, FRotator::ZeroRotator, false, DeltaSeconds);
        return;
    }
    FindSector();
    if (APlayerController* PC = Cast<APlayerController>(GetController()); PC && PC->IsLocalController())
    {
        PollInput(*PC, DeltaSeconds);
    }
    if (!Link && Sector.IsValid())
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
    // Keep the landing pad clear at launch, easing back as we leave the pier.
    const double Departure = FMath::SmoothStep(500., 11000., Origin.Size());
    const FVector Pivot = bInspect ? Origin : Origin +
        Facing.RotateVector(FVector(0, -119. - 360. * (1. - Departure), 252));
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

namespace
{
FString FlightRange(double Centimetres)
{
    const double Metres = Centimetres * .01;
    return Metres >= 999.5 ? FString::Printf(TEXT("%.2f km"), Metres * .001)
                           : FString::Printf(TEXT("%.0f m"), Metres);
}

const TCHAR* LaserStatus(EFlightLaser Laser)
{
    switch (Laser)
    {
    case EFlightLaser::Firing:   return TEXT("Auto fire on");
    case EFlightLaser::Range:    return TEXT("Out of range  /  310 m");
    case EFlightLaser::Arc:      return TEXT("Turn toward target");
    case EFlightLaser::Blocked:  return TEXT("Line of sight blocked");
    case EFlightLaser::TooClose: return TEXT("Too close");
    default:                     return TEXT("Auto fire off");
    }
}
}

void AFlightHUD::BeginPlay()
{
    Super::BeginPlay();
    // Cache native-sized glyphs. Enlarging the engine's small debug font blurs the dial.
    const auto MakeFont = [this](FName Face, int32 Points)
    {
        UFont* Font = NewObject<UFont>(this, NAME_None, RF_Transient);
        Font->FontCacheType = EFontCacheType::Runtime;
        Font->RuntimeFontSource = ERuntimeFontSource::CoreStyleDefault;
        Font->LegacyFontName = Face;
        Font->LegacyFontSize = Points;
        return Font;
    };
    LabelFont = MakeFont(TEXT("Regular"), 12);
    KeyFont = MakeFont(TEXT("Bold"), 12);
    SpeedFont = MakeFont(TEXT("BoldCondensed"), 34);
}

void AFlightHUD::DrawHUD()
{
    Super::DrawHUD();
    APlayerController* PC = GetOwningPlayerController();
    const AFlightPilot* Pilot = PC ? Cast<AFlightPilot>(PC->GetPawn()) : nullptr;
    if (!Canvas || !Pilot || Pilot->bHideHUD || !Pilot->Sector.IsValid() || !LabelFont) return;

    const float Scale = FMath::Min(Canvas->SizeX / 1920.f, Canvas->SizeY / 1080.f);
    if (Scale <= 0.f) return;
    const float W = Canvas->SizeX / Scale;
    const float H = Canvas->SizeY / Scale;
    const float Left = 54.f;
    const float Right = W - Left;
    const FLinearColor White(.87f, .95f, 1.f);
    const FLinearColor Muted(.56f, .72f, .81f);
    const FLinearColor Ice(.20f, .81f, .96f);
    const FLinearColor Amber(1.f, .54f, .17f);
    const FLinearColor Ink(.001f, .006f, .012f, .76f);

    // All coordinates are in 1080p design pixels. Align by the measured glyph run,
    // then snap once in viewport space, including on fractional window scales.
    const auto Label = [&](const FString& Text, float X, float Y, FLinearColor Color, UFont* Font, float Align = 0.f)
    {
        float Width = 0.f, Height = 0.f;
        Canvas->TextSize(Font, Text, Width, Height);
        const FVector2D Position(FMath::RoundToFloat((X - Align * Width) * Scale),
                                 FMath::RoundToFloat((Y - Height * .5f) * Scale));
        FCanvasTextItem Item(Position, FText::FromString(Text), Font, Color);
        Item.Scale = FVector2D(Scale, Scale);
        Item.bOutlined = true;
        Item.OutlineColor = Ink;
        Canvas->DrawItem(Item);
        return Width;
    };
    const auto Stroke = [&](FVector2D A, FVector2D B, FLinearColor Color, float Thickness = 1.5f)
    {
        DrawLine(A.X * Scale, A.Y * Scale, B.X * Scale, B.Y * Scale, Color, FMath::Max(1.f, Thickness * Scale));
    };
    const auto Meter = [&](float X, float Y, float Width, float Fraction, FLinearColor Color)
    {
        constexpr int32 Count = 10;
        const float Pitch = Width / Count;
        for (int32 I = 0; I < Count; ++I)
        {
            const float Start = (X + Pitch * I) * Scale;
            const float Span = (Pitch - 2.f) * Scale;
            DrawRect(Ink, Start, (Y - 3) * Scale, Span, 6 * Scale);
            const float Fill = FMath::Clamp(Fraction * Count - I, 0.f, 1.f);
            if (Fill > 0) DrawRect(Color, Start, (Y - 2) * Scale, Span * Fill, 4 * Scale);
        }
    };

    // Flight data lives above the controls, with a matching baseline for the contact.
    const FWaymarkDrive& Drive = Pilot->Drive;
    const float Base = H - 88;
    Label(FString::Printf(TEXT("%02.0f"), Pilot->SpeedMetres()), Left, Base - 44, White, SpeedFont);
    Label(TEXT("m/s"), Left + 60, Base - 37, Muted, LabelFont);
    Label(Drive.bBoost ? TEXT("BOOSTING") : TEXT("WAYMARK"), Left + 273, Base - 54, Ice, KeyFont, 1.f);
    const int32 LitTicks = FMath::RoundToInt(21.f * Pilot->SpeedMetres() / 83.f);
    for (int32 Mark = 0; Mark <= 20; ++Mark)
    {
        const float X = Left + 113 + Mark * 8;
        const float Length = Mark % 5 == 0 ? 11.f : 6.f;
        const bool bActive = Mark < LitTicks;
        Stroke({X, Base - 29}, {X, Base - 29 - Length}, bActive ? Ice : Muted, bActive ? 3.f : 1.f);
    }
    const FLinearColor Charge = Drive.bRecharging ? Muted : Ice;
    Label(Drive.bRecharging ? TEXT("REGEN") : TEXT("BOOST"), Left, Base, Charge, LabelFont);
    Meter(Left + 68, Base, 150, Drive.Energy * .01f, Charge);
    Label(FString::Printf(TEXT("%.0f%%"), Drive.Energy), Left + 273, Base, White, KeyFont, 1.f);

    const float Footer = H - 40;
    float Next = Left;
    const auto Hint = [&](const TCHAR* Key, const TCHAR* Action)
    {
        Next += Label(Key, Next, Footer, White, KeyFont) + 8;
        Next += Label(Action, Next, Footer, Muted, LabelFont) + 26;
    };
    Hint(TEXT("WASD"), TEXT("Thrust"));
    Hint(TEXT("Q/E"), TEXT("Down/up"));
    Hint(TEXT("Shift"), TEXT("Boost"));
    Hint(TEXT("RMB"), TEXT("Steer"));
    Next = Right;
    const auto RightHint = [&](const TCHAR* Key, const TCHAR* Action)
    {
        Next -= Label(Action, Next, Footer, Muted, LabelFont, 1.f) + 8;
        Next -= Label(Key, Next, Footer, White, KeyFont, 1.f) + 26;
    };
    RightHint(TEXT("H"), TEXT("HUD"));
    if (!Pilot->Link) RightHint(TEXT("R"), TEXT("Reset"));
    RightHint(TEXT("C"), TEXT("Orbit"));
    if (!Pilot->Link) RightHint(TEXT("1\u20135"), TEXT("Tour"));
    RightHint(TEXT("N"), TEXT("Waypoint"));

    const FVector Origin = Pilot->GetActorLocation();
    const double Outside = FVector::Distance(Origin, AFlightSector::MapPoint(FVector::ZeroVector)) - 400000.;
    if (Outside > 0.)
    {
        Label(FString::Printf(TEXT("RADIATION    /    Return to sector    +%s"), *FlightRange(Outside)),
            W * .5f, 46, FLinearColor(1.f, .31f, .12f), KeyFont, .5f);
    }

    // Clip a ray from the optical centre to the instrument-safe rectangle. Camera
    // space keeps it pointing the right way behind the ship and during orbit.
    const auto Bearing = [&](const FVector& Point, FLinearColor Color, float Inset)
    {
        FVector Eye;
        FRotator View;
        PC->GetPlayerViewPoint(Eye, View);
        const FVector Local = View.UnrotateVector(Point - Eye);
        FVector2D Dir(Local.Y, -Local.Z);
        if (!Dir.Normalize()) Dir = FVector2D(1, 0);
        const FVector2D Centre(W * .5, H * .5);
        const double EdgeX = Centre.X - 46 - Inset;
        const double EdgeY = Centre.Y - (Dir.Y > 0 ? 208 : 82) - Inset;
        const double Limit = FMath::Max(FMath::Abs(Dir.X) / EdgeX, FMath::Abs(Dir.Y) / EdgeY);
        const FVector2D Tip = Centre + Dir / Limit;
        const FVector2D Normal(-Dir.Y, Dir.X);
        for (int32 Side : {-1, 1})
        {
            const FVector2D Wing = Tip - Dir * 13. + Normal * (Side * 8.);
            Stroke(Tip, Wing, Ink, 4.f);
            Stroke(Tip, Wing, Color, 2.f);
        }
    };

    const bool bNavigating = Pilot->Waypoint != INDEX_NONE;
    const FVector GateLabel = AFlightSector::MapPoint(FVector(0, 147, -900));
    FVector2D GateScreen;
    if (FVector::DistSquared(GateLabel, Origin) < FMath::Square(140000.) &&
        PC->ProjectWorldLocationToScreen(GateLabel, GateScreen, true) &&
        Pilot->ClearSight(Origin, GateLabel) && GateScreen.Y > Scale * 62.f && GateScreen.Y < Scale * (H - 175.f))
    {
        Label(TEXT("GATE TO M2"), GateScreen.X / Scale, GateScreen.Y / Scale, Ice, LabelFont, .5f);
    }
    if (bNavigating)
    {
        const FMapOneWaypoint& Stop = Waypoints[Pilot->Waypoint];
        const FVector Point = AFlightSector::MapPoint(Stop.GodotMetres);
        const FString Range = FlightRange(FVector::Distance(Origin, Point));
        Label(Stop.Name, W * .5f - 10, Base, Ice, KeyFont, 1.f);
        Stroke({W * .5, Base - 7}, {W * .5, Base + 7}, Ice, 1.f);
        Label(Range, W * .5f + 10, Base, White, LabelFont);

        FVector2D Pixel;
        if (PC->ProjectWorldLocationToScreen(Point, Pixel, true) &&
            Pixel.X >= 28 * Scale && Pixel.X <= (W - 28) * Scale &&
            Pixel.Y >= 28 * Scale && Pixel.Y <= (H - 190) * Scale)
        {
            const FVector2D P = Pixel / Scale;
            for (int32 DX : {-1, 1})
            {
                for (int32 DY : {-1, 1})
                {
                    const FVector2D A = P + FVector2D(DX * 11, 0);
                    const FVector2D B = P + FVector2D(0, DY * 11);
                    Stroke(A, B, Ink, 4.f);
                    Stroke(A, B, Ice, 2.f);
                }
            }
        }
        else Bearing(Point, Ice, 0.f);
    }

    if (Pilot->Link)
    {
        Label(Pilot->Link->Status(), Right, Base, Ice, KeyFont, 1.f);
        return;
    }
    const FSentinelCombat& Combat = Pilot->Combat;
    if (Combat.Respawn > 0.f)
    {
        Label(TEXT("SENTINEL DESTROYED"), Right, Base - 29, Amber, KeyFont, 1.f);
        Label(FString::Printf(TEXT("New contact in %d s     Kills  %d"), FMath::CeilToInt(Combat.Respawn), Combat.Kills),
            Right, Base, White, LabelFont, 1.f);
        return;
    }

    const FVector Target = Pilot->Sector->TargetPosition();
    FVector2D Screen;
    float Radius;
    const bool bVisible = Pilot->ProjectContact(*PC, Screen, Radius);
    const bool bObscured = !bVisible && Radius > 0.f;
    if (bVisible)
    {
        const FVector2D Centre = Screen / Scale;
        const float R = Radius / Scale + (Combat.bSelected ? 10.f : 5.f);
        const float Arm = Combat.bSelected ? 15.f : 9.f;
        for (int32 DX : {-1, 1})
        {
            for (int32 DY : {-1, 1})
            {
                const FVector2D Corner = Centre + FVector2D(DX * R, DY * R);
                Stroke(Corner, Corner - FVector2D(DX * Arm, 0), Amber, 2.f);
                Stroke(Corner, Corner - FVector2D(0, DY * Arm), Amber, 2.f);
            }
            if (Combat.bSelected)
                Stroke(Centre + FVector2D(DX * R, 0), Centre + FVector2D(DX * (R + 9), 0), Amber, 2.f);
        }
    }
    else if (Combat.bSelected || !bNavigating)
    {
        if (!bObscured) Bearing(Target, Amber, bNavigating ? 36.f : 0.f);
    }
    else return;

    const float ContactX = Right - 284;
    const float Heading = Base - (Combat.bSelected ? 82 : 29);
    Label(Combat.bSelected ? TEXT("SENTINEL    /    LOCK") : TEXT("SENTINEL"), ContactX, Heading, Amber, KeyFont);
    Label(FlightRange(FVector::Distance(Target, Origin)), Right, Heading, White, KeyFont, 1.f);
    if (!Combat.bSelected)
    {
        const TCHAR* Action = bVisible ? TEXT("Tab  or  left click to lock") :
            (bObscured ? TEXT("Contact obscured") : TEXT("Turn toward contact"));
        Label(Action, ContactX, Base, White, LabelFont);
        return;
    }

    const auto Health = [&](const TCHAR* Name, float Y, float Value, float Max, FLinearColor Color)
    {
        Label(Name, ContactX, Y, Color, LabelFont);
        Meter(ContactX + 68, Y, 160, Value / Max, Color);
        Label(FString::Printf(TEXT("%.0f"), Value), Right, Y, Color, KeyFont, 1.f);
    };
    Health(TEXT("Shield"), Base - 54, Combat.Shield, Combat.MaxShield, Ice);
    Health(TEXT("Hull"), Base - 30, Combat.Hull, Combat.MaxHull, White);
    Label(TEXT("Space"), ContactX, Base, White, KeyFont);
    Label(LaserStatus(Combat.Laser), ContactX + 68, Base, Combat.bAuto ? Amber : Muted, LabelFont);
}
