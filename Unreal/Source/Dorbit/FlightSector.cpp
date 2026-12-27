#include "FlightSector.h"

#include "FlightPilot.h"
#if WITH_EDITOR
#include "AssetCompilingManager.h"
#include "ContentStreaming.h"
#include "Materials/Material.h"
#endif
#include "Camera/PlayerCameraManager.h"
#include "Components/BoxComponent.h"
#include "Components/DirectionalLightComponent.h"
#include "Components/SphereComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/PostProcessVolume.h"
#include "Components/PointLightComponent.h"
#include "Components/SkyLightComponent.h"
#include "Dom/JsonObject.h"
#include "Engine/StaticMesh.h"
#include "Engine/World.h"
#include "GameFramework/PlayerController.h"
#include "InputKeyEventArgs.h"
#include "Kismet/KismetSystemLibrary.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Materials/MaterialInterface.h"
#include "Misc/FileHelper.h"
#include "NiagaraFunctionLibrary.h"
#include "NiagaraSystem.h"
#include "Serialization/JsonSerializer.h"
#include "UnrealClient.h"

IMPLEMENT_PRIMARY_GAME_MODULE(FDefaultGameModuleImpl, Dorbit, "Dorbit");
DEFINE_LOG_CATEGORY_STATIC(LogFlightTrial, Log, All);

namespace
{
template <typename T>
T* TrialAsset(const TCHAR* Name)
{
    const FString Path = FString::Printf(TEXT("/Game/Trial/%s.%s"), Name, Name);
    return LoadObject<T>(nullptr, *Path);
}

FLinearColor DirectionColor(const FVector& V)
{
    return FLinearColor(V.X, V.Y, V.Z, 1.f);
}

void RegisterObstacle(UShapeComponent* Shape, const FVector& Position)
{
    Shape->SetWorldLocation(Position);
    Shape->SetCollisionProfileName(TEXT("BlockAll"));
    Shape->SetGenerateOverlapEvents(false);
    Shape->RegisterComponent();
}
}

AFlightMode::AFlightMode()
{
    DefaultPawnClass = AFlightPilot::StaticClass();
    HUDClass = AFlightHUD::StaticClass();
}

void AFlightMode::StartPlay()
{
    AFlightSector* Sector = GetWorld()->SpawnActor<AFlightSector>();
    Super::StartPlay();
#if WITH_EDITOR
    // On a fresh import the editor can defer shaders until first use. A
    // material can still be deferred after FinishAllCompilation. Include
    // the pilot and collect the parent of each dynamic material just once.
    TSet<UMaterial*> Surfaces;
    auto Collect = [&Surfaces](AActor* Actor)
    {
        if (!Actor) return;
        TInlineComponentArray<UStaticMeshComponent*> Meshes(Actor);
        for (auto* Mesh : Meshes)
            for (auto* Material : Mesh->GetMaterials())
                if (Material) Surfaces.Add(Material->GetBaseMaterial());
    };
    Collect(Sector);
    if (auto* PC = GetWorld()->GetFirstPlayerController()) Collect(PC->GetPawn());
    FAssetCompilingManager::Get().FinishAllCompilation();
    for (auto* Material : Surfaces)
        if (Material) Material->EnsureIsComplete();
    // These graphs use custom coordinates invisible to the texture streamer.
    for (const TCHAR* Name : {TEXT("M_Docks"), TEXT("M_DockMarkings_0"), TEXT("M_Orbit")})
    {
        if (auto* Surface = TrialAsset<UMaterialInterface>(Name))
        {
            Surface->SetForceMipLevelsToBeResident(false, false, 10.f);
        }
    }
    IStreamingManager::Get().StreamAllResources(10.f);
#endif
}

AFlightSector::AFlightSector()
{
    PrimaryActorTick.bCanEverTick = true;
    SetRootComponent(CreateDefaultSubobject<USceneComponent>(TEXT("Sector")));
}

UStaticMeshComponent* AFlightSector::Model(const TCHAR* Name, const FVector& Position, double Scale)
{
    auto* Part = NewObject<UStaticMeshComponent>(this);
    Part->SetCollisionEnabled(ECollisionEnabled::NoCollision);
    Part->SetGenerateOverlapEvents(false);
    Part->SetWorldLocation(Position);
    Part->SetWorldScale3D(FVector(Scale));
    UStaticMesh* Mesh = Name[0] == '/' ? LoadObject<UStaticMesh>(nullptr, Name) : TrialAsset<UStaticMesh>(Name);
    bAssetsReady &= Mesh != nullptr;
    Part->SetStaticMesh(Mesh);
    Part->RegisterComponent();
    return Part;
}

UPointLightComponent* AFlightSector::Lamp(const FVector& Position, const FLinearColor& Color, float Radius, float Power)
{
    auto* Light = NewObject<UPointLightComponent>(this);
    Light->SetWorldLocation(Position);
    Light->SetCastShadows(false);
    Light->SetLightColor(Color);
    Light->SetIntensity(Power);
    Light->SetAttenuationRadius(Radius);
    Light->RegisterComponent();
    return Light;
}

void AFlightSector::Beacon(const FVector& Position, const FLinearColor& Color, float Diameter)
{
    auto* Lens = Glow(TEXT("/Engine/BasicShapes/Sphere.Sphere"), Color, TEXT("M_Beacon"));
    Lens->SetWorldLocation(Position);
    Lens->SetWorldScale3D(FVector(Diameter));
}

void AFlightSector::BuildStation()
{
    // Fly alongside the apron. The gap between the towers stays clear of the asteroid belt.
    const FVector Origin = MapPoint(FVector(-38, -8, 0));
    Model(TEXT("Outpost"), Origin, 1.0);
    const FLinearColor Warning(1.f,.04f,.008f);
    Beacon(Origin + FVector(28864,-3496,8960), Warning, 14.f);
    Beacon(Origin + FVector(28864,4864,15360), Warning, 16.f);
    // Recessed guidance lights down the inside edge of the runway.
    for (int32 I = 0; I < 10; ++I)
    {
        Beacon(Origin + FVector(2360 + I * 2420,-525,-550), FLinearColor(.11f,.68f,1.f), 1.45f);
    }
    FString Json;
    TArray<TSharedPtr<FJsonValue>> Boxes;
    const FString Path = FPaths::ProjectContentDir() / TEXT("Trial/Data/collision.json");
    if (!FFileHelper::LoadFileToString(Json, *Path) ||
        !FJsonSerializer::Deserialize(TJsonReaderFactory<>::Create(Json), Boxes) || Boxes.IsEmpty())
    {
        UE_LOG(LogFlightTrial, Error, TEXT("Missing Outpost collision data: %s"), *Path);
        bAssetsReady = false;
        return;
    }
    for (const auto& Entry : Boxes)
    {
        const auto& Box = Entry->AsObject();
        auto Vector = [&Box](const TCHAR* Key)
        {
            const auto& A = Box->GetArrayField(Key);
            return FVector(-A[2]->AsNumber(), A[0]->AsNumber(), A[1]->AsNumber()) * 100.;
        };
        auto* Collider = NewObject<UBoxComponent>(this);
        Collider->InitBoxExtent(Vector(TEXT("size")).GetAbs() * .5);
        RegisterObstacle(Collider, Origin + Vector(TEXT("position")));
    }
    for (int32 I = 0; I < 6; ++I)
    {
        const FLinearColor Color = I % 2 ? FLinearColor(1.f,.39f,.11f) : FLinearColor(.32f,.74f,1.f);
        Lamp(Origin + FVector(650 + I * 4650, -1450, -130), Color, 2400.f, 9500.f);
    }
    for (int32 Side : {-1, 1})
    {
        const FLinearColor Gold(1.f,.33f,.075f);
        Beacon(Origin + FVector(26305, Side * 1440, 2660), Gold, 17.f);
        Lamp(Origin + FVector(25800, Side * 1440, 420), Gold, 3340.f, 65000.f);
        Lamp(Origin + FVector(26100, Side * 1440, 1540), Gold, 2720.f, 40000.f);
    }
    // Work bays along the launch pad, in the authored station coordinates.
    auto Pad = [this, Origin](FVector At, FLinearColor Hue, float Watts, float Range)
    {
        const FVector P = Origin + FVector(28200.,0.,-600.) + FVector(-At.Z,At.X,At.Y) * 40.;
        Lamp(P, Hue, Range * 100.f, Watts * 3100.f);
    };
    Pad({-28,9,701}, {.40f,.74f,1.f}, 2.8f, 11);
    Pad({-41,6,685}, {1.f,.41f,.12f}, 4.f, 14);
    Pad({-39,6,715}, {1.f,.34f,.06f}, 2.3f, 10);
    Pad({-8,10,641}, {1.f,.62f,.27f}, 8.f, 22);
    Pad({25,16,660}, {.39f,.66f,1.f}, 7.f, 20);
}

void AFlightSector::BuildSky()
{
    Sky = Model(TEXT("/Engine/BasicShapes/Sphere.Sphere"), FVector::ZeroVector, 60000.);
    Sky->SetCastShadow(false);
    SkySurface = Sky->CreateDynamicMaterialInstance(0, TrialAsset<UMaterialInterface>(TEXT("M_Orbit")));
    // The same analytic shading on an opaque surface at the actual radius
    // occludes the far side of the orbital wreckage. The sky supplies the limb.
    constexpr double BackdropScale = 4000. / 1200.;
    Colony = Model(TEXT("/Engine/BasicShapes/Sphere.Sphere"),
        MapPoint(FVector(-1900,1050,-3400) * BackdropScale), 2. * 1300. * BackdropScale);
    Colony->SetCastShadow(false);
    Colony->SetMaterial(0, SkySurface);
    const FVector SunDirection = FVector(-.414,-.792,.45).GetSafeNormal();
    SkySurface->SetVectorParameterValue(TEXT("SunDirection"), DirectionColor(SunDirection));
    auto* Sun = NewObject<UDirectionalLightComponent>(this);
    Sun->SetWorldRotation((-SunDirection).Rotation());
    Sun->SetLightColor(FLinearColor(1.f,.828f,.658f));
    Sun->SetIntensity(6.6f);
    Sun->SetForwardShadingPriority(1);
    Sun->SetLightSourceAngle(1.65f);
    Sun->RegisterComponent();

    auto* Fill = NewObject<USkyLightComponent>(this);
    Fill->SetIntensity(1.72f);
    Fill->SetLowerHemisphereColor(FLinearColor(.035f,.055f,.092f));
    Fill->RegisterComponent();
    Fill->RecaptureSky();

    // Broad cool bounce picks out the fractured faces on the shadow side of
    // the basalt. Keep the primary shadow direction fixed to the solar disc.
    auto* Bounce = NewObject<UDirectionalLightComponent>(this);
    Bounce->SetWorldRotation(FVector(.71, -.67, -.24).Rotation());
    Bounce->SetLightColor(FLinearColor(.37f,.64f,1.f));
    Bounce->SetIntensity(1.74f);
    Bounce->SetLightSourceAngle(14.f);
    Bounce->SetCastShadows(false);
    Bounce->RegisterComponent();
    auto* Grade = GetWorld()->SpawnActor<APostProcessVolume>();
    Grade->bUnbound = true;
    auto& Look = Grade->Settings;
    Look.bOverride_BloomIntensity = true;
    Look.BloomIntensity = .54f;
    Look.bOverride_BloomThreshold = true;
    Look.BloomThreshold = .8f;
    Look.bOverride_VignetteIntensity = true;
    Look.VignetteIntensity = .41f;
    Look.bOverride_LensFlareIntensity = true;
    Look.LensFlareIntensity = 0.f;
    Look.bOverride_ColorGainShadows = true;
    Look.ColorGainShadows = FVector4(.96f,1.04f,1.12f,1.05f);
    Look.bOverride_ColorSaturation = true;
    Look.ColorSaturation = FVector4(1.f,.99f,.96f,.89f);
}

UStaticMeshComponent* AFlightSector::Glow(const TCHAR* Shape, const FLinearColor& Color, const TCHAR* MaterialName)
{
    UStaticMeshComponent* Part = Model(Shape, FVector::ZeroVector, 1.);
    Part->SetCastShadow(false);
    // Keep the translucent draw ready even before the first short pulse.
    auto* Material = TrialAsset<UMaterialInterface>(MaterialName);
    bAssetsReady &= Material != nullptr;
    if (UMaterialInstanceDynamic* Surface = Part->CreateDynamicMaterialInstance(0, Material))
    {
        Surface->SetVectorParameterValue(TEXT("Tint"), Color);
        Surface->SetScalarParameterValue(TEXT("Age"), 1.f);
    }
    return Part;
}

void AFlightSector::BeginPlay()
{
    Super::BeginPlay();
    bTest = FParse::Param(FCommandLine::Get(), TEXT("DorbitSmoke"));
    BuildStation();
    BuildField();
    BuildDust();
    BuildSky();
    Enemy = Model(TEXT("Sentinel"), FVector(7150, -1150, 300), 1.15);
    Enemy->SetWorldRotation(FRotator(0, 180, 0));
    const TCHAR* Sphere = TEXT("/Engine/BasicShapes/Sphere.Sphere");
    Shield = Glow(Sphere, FLinearColor(.12f,2.f,6.f), TEXT("M_Shield"));
    Shield->SetWorldScale3D(FVector(9.3));
    Beam = Glow(TEXT("/Engine/BasicShapes/Cylinder.Cylinder"), FLinearColor(.43f,5.f,15.f));
    Detonation = Glow(Sphere, FLinearColor::White, TEXT("M_Detonation"));
    Flash = Lamp(FVector::ZeroVector, FLinearColor::White, 1900.f, 0);
    ExhaustLight = Lamp(FVector::ZeroVector, FLinearColor(.05f,.52f,1.f), 430.f, 0);
    for (int32 I = 0; I < 2; ++I)
    {
        Jets.Add(Glow(Sphere, FLinearColor::White, TEXT("M_Exhaust")));
    }
    Blast = TrialAsset<UNiagaraSystem>(TEXT("SimpleExplosion"));
    Sparks = TrialAsset<UNiagaraSystem>(TEXT("DirectionalBurst"));
    bAssetsReady &= Blast && Sparks && TrialAsset<UMaterialInterface>(TEXT("M_Orbit")) &&
        TrialAsset<UStaticMesh>(TEXT("Waymark"));
    if (!bAssetsReady)
    {
        UE_LOG(LogFlightTrial, Error, TEXT("Incomplete sector. Run Unreal/trial.py prepare before playing."));
    }
}

FVector AFlightSector::TargetPosition() const
{
    return Enemy ? Enemy->GetComponentLocation() : FVector(7150, -1150, 300);
}

void AFlightSector::SetTargetVisible(bool bVisible)
{
    if (Enemy) Enemy->SetVisibility(bVisible);
}

void AFlightSector::SetDrive(const FTransform& HullTransform, float Power, bool bBoost)
{
    if (Jets.Num() != 2) return;
    Throttle = FMath::FInterpTo(Throttle, bBoost ? 1.f : Power * .46f, GetWorld()->GetDeltaSeconds(), 7.f);
    const double Length = 46. + 255. * Throttle;
    for (int32 I = 0; I < 2; ++I)
    {
        // Extend the enclosing volume through the nozzle. The material still
        // places the plume's hot core exactly on the exhaust grille.
        const FVector Nozzle(-269 - .5 * Length, I ? 102 : -102, 11);
        Jets[I]->SetWorldTransform(FTransform(HullTransform.GetRotation(),
            HullTransform.TransformPosition(Nozzle), FVector((Length + 110.) * .01, .78, .68)));
        if (auto* Surface = Cast<UMaterialInstanceDynamic>(Jets[I]->GetMaterial(0)))
        {
            Surface->SetVectorParameterValue(TEXT("Axis"), DirectionColor(-HullTransform.GetUnitAxis(EAxis::X)));
            Surface->SetScalarParameterValue(TEXT("Extent"), Length);
        }
    }
    ExhaustLight->SetWorldLocation(HullTransform.TransformPosition(FVector(-340, 0, 8)));
    ExhaustLight->SetIntensity(32.f + 235.f * Throttle);
}

void AFlightSector::FireLaser(const FVector& Start, const FVector& End, bool bShield, bool bKilled)
{
    const FVector TowardPilot = (Start - End).GetSafeNormal();
    const FVector Contact = End + TowardPilot * (bShield ? 465. : 260.);
    bShieldStrike = bShield && !bKilled;
    bDetonating = bKilled;
    if (bKilled)
    {
        Detonation->SetWorldLocation(End);
        Detonation->SetWorldScale3D(FVector(4.));
        CastChecked<UMaterialInstanceDynamic>(Detonation->GetMaterial(0))->SetScalarParameterValue(TEXT("Age"), 0.f);
    }
    if (auto* Surface = Cast<UMaterialInstanceDynamic>(Shield->GetMaterial(0)))
    {
        Surface->SetVectorParameterValue(TEXT("Hit"), DirectionColor(TowardPilot));
        Surface->SetScalarParameterValue(TEXT("Age"), bShieldStrike ? 0.f : 1.f);
    }
    CastChecked<UMaterialInstanceDynamic>(Beam->GetMaterial(0))->SetScalarParameterValue(TEXT("Age"), 0.f);
    PulseAge = 0.f;
    FlashPower = bKilled ? 54000.f : 5300.f;
    Flash->SetLightColor(bShield ? FLinearColor(.07f,.47f,1.f) : FLinearColor(1.f,.23f,.035f));
    Flash->SetWorldLocation(Contact);
    Flash->SetIntensity(FlashPower);
    if (!bShield && Blast && Sparks)
    {
        UNiagaraFunctionLibrary::SpawnSystemAtLocation(GetWorld(), bKilled ? Blast.Get() : Sparks.Get(),
            bKilled ? End : Contact, TowardPilot.Rotation(), FVector(bKilled ? 11. : 1.8));
    }
}

void AFlightSector::TrackLaser(const FVector& Start)
{
    if (PulseAge >= .18f) return;
    const FVector Target = bDetonating ? Detonation->GetComponentLocation() : TargetPosition();
    const FVector Delta = Target - Start;
    const double Distance = Delta.Size();
    const double Radius = bShieldStrike ? 465. : 260.;
    if (Distance <= Radius)
    {
        Beam->SetWorldScale3D(FVector::ZeroVector);
        return;
    }
    const FVector Path = Delta * (1. - Radius / Distance);
    Beam->SetWorldTransform(FTransform(FRotationMatrix::MakeFromZ(Path).ToQuat(),
        Start + Path * .5, FVector(.13, .13, Path.Size() * .01)));
    Flash->SetWorldLocation(Start + Path);
}

void AFlightSector::Tick(float DeltaSeconds)
{
    Super::Tick(DeltaSeconds);
    TimeInFlight += DeltaSeconds;
    UpdateField();
    for (int32 I = 0; I < Spinning.Num(); ++I)
    {
        const double Rate = (I % 2 ? .77 : -.56) * DeltaSeconds;
        Spinning[I]->AddLocalRotation(FRotator(Rate * .56, Rate, Rate * .3));
    }
    const double Phase = TimeInFlight * .37;
    const FVector Location(7150 + 850 * FMath::Sin(Phase), -1150 + 1300 * FMath::Sin(Phase * .72),
                           300 + 580 * FMath::Sin(Phase * 1.67));
    Enemy->SetWorldLocationAndRotation(Location, FRotator(3 * FMath::Sin(Phase), 180 + 18 * FMath::Sin(Phase), -9 * FMath::Cos(Phase)));
    PulseAge += DeltaSeconds;
    if (PulseAge - DeltaSeconds < .5f)
    {
        Flash->SetIntensity(FlashPower * FMath::Exp(-PulseAge * 16.f));
        if (PulseAge >= .5f) Flash->SetIntensity(0);
        auto Fade = [this](UStaticMeshComponent* Effect, float Lifetime)
        {
            CastChecked<UMaterialInstanceDynamic>(Effect->GetMaterial(0))->SetScalarParameterValue(
                TEXT("Age"), FMath::Min(1.f, PulseAge / Lifetime));
        };
        Fade(Beam, .18f);
        if (bShieldStrike) Fade(Shield, .34f);
        if (bDetonating)
        {
            Detonation->SetWorldScale3D(FVector(4. + 24. * FMath::Sqrt(PulseAge * 2.f)));
            Fade(Detonation, .5f);
        }
    }
    Shield->SetWorldLocation(Location);
    APlayerController* PC = GetWorld()->GetFirstPlayerController();
    if (SkySurface && PC && PC->PlayerCameraManager)
    {
        const FVector Camera = PC->PlayerCameraManager->GetCameraLocation();
        Drift(Camera, PC->PlayerCameraManager->GetCameraRotation(), DeltaSeconds);
        Sky->SetWorldLocation(Camera);
        const FVector Offset = (MapPoint(FVector::ZeroVector) - Camera) * .003;
        SkySurface->SetVectorParameterValue(TEXT("PlanetOffset"), DirectionColor(FVector(3400,-1900,1050) + Offset));
        SkySurface->SetVectorParameterValue(TEXT("MoonOffset"), DirectionColor(FVector(4600,855,1250) + Offset));
    }
    if (bTest) RunSmokeTest();
}

void AFlightSector::RunSmokeTest()
{
    APlayerController* PC = GetWorld()->GetFirstPlayerController();
    AFlightPilot* Pilot = PC ? Cast<AFlightPilot>(PC->GetPawn()) : nullptr;
    auto Capture = [](const TCHAR* Name)
    {
        const FString File = FPaths::ConvertRelativePathToFull(FPaths::ProjectSavedDir() / Name);
        FScreenshotRequest::RequestScreenshot(File, false, false);
    };
    if (Pilot && SmokeStep == 0 && TimeInFlight > 2.f)
    {
        CheckField();
        Capture(TEXT("Approach.png"));
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::N, IE_Pressed, 1.f));
        SmokeStep = 1;
    }
    else if (Pilot && SmokeStep == 1 && TimeInFlight > 3.f)
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::N, IE_Released, 0.f));
        if (!Pilot->HasWaypoint())
        {
            UE_LOG(LogFlightTrial, Error, TEXT("Navigation did not select Outpost 01"));
            bAssetsReady = false;
        }
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::Tab, IE_Pressed, 1.f));
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::SpaceBar, IE_Pressed, 1.f));
        SmokeStep = 2;
    }
    else if (PC && SmokeStep == 2 && bShieldStrike && PulseAge >= .083f && PulseAge < .18f)
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::Tab, IE_Released, 0.f));
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::SpaceBar, IE_Released, 0.f));
        Capture(TEXT("Impact.png"));
        SmokeStep = 3;
    }
    else if (Pilot && SmokeStep == 3 && Pilot->KillCount() == 1 && PulseAge >= .2f)
    {
        Capture(TEXT("Destruction.png"));
        SmokeStep = 4;
    }
    else if (SmokeStep == 4 && PulseAge >= .6f)
    {
        Capture(TEXT("Debris.png"));
        SmokeStep = 5;
    }
    else if (PC && SmokeStep == 5 && TimeInFlight > 9.f)
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::W, IE_Pressed, 1.f));
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::LeftShift, IE_Pressed, 1.f));
        SmokeStep = 6;
    }
    else if (Pilot && SmokeStep == 6 && TimeInFlight > 11.5f)
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::W, IE_Released, 0.f));
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::LeftShift, IE_Released, 0.f));
        if (Pilot->SpeedMetres() > 70.f && Pilot->GetActorLocation().X > 9000.)
        {
            Capture(TEXT("Boost.png"));
            SmokeStep = 7;
        }
        else SmokeStep = -1;
    }
    else if (Pilot && SmokeStep == 7 && TimeInFlight > 14.f && Pilot->SpeedMetres() < 1.f)
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::C, IE_Pressed, 1.f));
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::H, IE_Pressed, 1.f));
        SmokeStep = 8;
    }
    else if (Pilot && SmokeStep == 8 && TimeInFlight > 15.f && Pilot->IsInspecting() && Pilot->IsHUDHidden())
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::C, IE_Released, 0.f));
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::H, IE_Released, 0.f));
        Capture(TEXT("Waymark.png"));
        SmokeStep = 9;
    }
    else if (Pilot && SmokeStep == 9 && TimeInFlight > 21.f && Pilot->KillCount() == 1 && Enemy->IsVisible())
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::R, IE_Pressed, 1.f));
        SmokeStep = 10;
    }
    else if (SmokeStep == 10 && Pilot && TimeInFlight > 22.f)
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::R, IE_Released, 0.f));
        if (Pilot->KillCount() != 0 || Pilot->IsInspecting() || Pilot->IsHUDHidden() || Pilot->HasWaypoint() ||
            !Pilot->GetActorLocation().IsNearlyZero() || !Enemy->IsVisible())
            SmokeStep = -1;
        else
        {
            PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::H, IE_Pressed, 1.f));
            SmokeStep = 11;
        }
    }
    else if (Pilot && SmokeStep >= 11 && SmokeStep < 21)
    {
        static const FKey Stops[] = {EKeys::One, EKeys::Two, EKeys::Three, EKeys::Four, EKeys::Five};
        static const TCHAR* Photos[] = {TEXT("Docks.png"), TEXT("Channel.png"), TEXT("Wreck.png"),
            TEXT("Gate.png"), TEXT("Aegis.png")};
        const int32 Index = (SmokeStep - 11) / 2;
        const float Start = 22.25f + 2.5f * Index;
        if (SmokeStep % 2 == 1 && TimeInFlight > Start)
        {
            if (Index == 0) PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::H, IE_Released, 0.f));
            PC->InputKey(FInputKeyEventArgs::CreateSimulated(Stops[Index], IE_Pressed, 1.f));
            ++SmokeStep;
        }
        else if (SmokeStep % 2 == 0 && TimeInFlight > Start + 2.f)
        {
            PC->InputKey(FInputKeyEventArgs::CreateSimulated(Stops[Index], IE_Released, 0.f));
            if (TourStop != Index + 1 || !Pilot->IsHUDHidden() || !Pilot->GetActorLocation().Equals(LastStop, 1.))
                SmokeStep = -1;
            else
            {
                Capture(Photos[Index]);
                ++SmokeStep;
            }
        }
    }
    if (TimeInFlight > 35.f)
    {
        bTest = false;
        if (bAssetsReady && SmokeStep == 21)
        {
            UE_LOG(LogFlightTrial, Display, TEXT("DORBIT_TRIAL_SMOKE_OK"));
        }
        else
        {
            UE_LOG(LogFlightTrial, Error, TEXT("Trial failed at step %d"), SmokeStep);
        }
        UKismetSystemLibrary::QuitGame(this, PC, EQuitPreference::Quit, true);
    }
}
