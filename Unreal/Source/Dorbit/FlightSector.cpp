#include "FlightSector.h"

#include "FlightPilot.h"
#include "FlightLink.h"
#if WITH_EDITOR
#include "AssetCompilingManager.h"
#include "ContentStreaming.h"
#include "Materials/Material.h"
#endif
#include "Camera/PlayerCameraManager.h"
#include "Components/BoxComponent.h"
#include "Components/DirectionalLightComponent.h"
#include "Components/InstancedStaticMeshComponent.h"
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
    if (FFlightLink::IsWingman())
    {
        Super::StartPlay();
        return;
    }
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
    BuildCombatFX();
    ExhaustLight = Lamp(FVector::ZeroVector, FLinearColor(.05f,.52f,1.f), 430.f, 0);
    for (int32 I = 0; I < 2; ++I)
    {
        Jets.Add(Glow(Sphere, FLinearColor::White, TEXT("M_Exhaust")));
    }
    bAssetsReady &= TrialAsset<UMaterialInterface>(TEXT("M_Orbit")) &&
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
    if (bVisible && !Beams.IsEmpty())
    {
        ClearCombatFX();
        ShotIndex = 0;
    }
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

void AFlightSector::BuildCombatFX()
{
    const TCHAR* Plane = TEXT("/Engine/BasicShapes/Plane.Plane");
    Shield = Glow(TEXT("/Engine/BasicShapes/Sphere.Sphere"), FLinearColor(.06f,1.7f,4.6f), TEXT("M_Shield"));
    Shield->SetWorldScale3D(FVector(9.3));
    for (int32 I = 0; I < 2; ++I)
        Beams.Add(Glow(Plane, FLinearColor(.32f,.92f,1.84f)));
    Strike = Glow(Plane, FLinearColor::White, TEXT("M_Strike"));
    for (int32 I = 0; I < 8; ++I)
    {
        const FLinearColor Seed(I * .376f, I * .729f, 0.f);
        Plumes.Add(Glow(Plane, Seed, TEXT("M_Detonation")));
    }
    Flash = Lamp(FVector::ZeroVector, FLinearColor::White, 1900.f, 0);
    MuzzleLight = Lamp(FVector::ZeroVector, FLinearColor(.07f,.54f,1.f), 520.f, 0);

    auto Batch = [this](UStaticMesh* Mesh, const TCHAR* Name)
    {
        auto* Part = NewObject<UInstancedStaticMeshComponent>(this);
        auto* Surface = TrialAsset<UMaterialInterface>(Name);
        bAssetsReady &= Mesh && Surface;
        Part->SetStaticMesh(Mesh);
        Part->SetMaterial(0, Surface);
        Part->SetCollisionEnabled(ECollisionEnabled::NoCollision);
        Part->SetGenerateOverlapEvents(false);
        Part->SetCastShadow(false);
        Part->SetCanEverAffectNavigation(false);
        Part->SetNumCustomDataFloats(1);
        Part->RegisterComponent();
        return Part;
    };
    Tracers = Batch(Beams[0]->GetStaticMesh(), TEXT("M_Tracer"));
    ShieldCells = Batch(Beams[0]->GetStaticMesh(), TEXT("M_ShieldCell"));
    for (const TCHAR* Shape : {TEXT("HullFin"), TEXT("HullWedge"), TEXT("HullKeel")})
        Shrapnel.Add(Batch(TrialAsset<UStaticMesh>(Shape), TEXT("M_Spall")));
    ClearCombatFX();
}

void AFlightSector::ClearCombatFX()
{
    PulseAge = 3.f;
    bShieldStrike = bShieldBreak = bDetonating = false;
    Flash->SetIntensity(0);
    MuzzleLight->SetIntensity(0);
    for (auto& Beam : Beams) Beam->SetVisibility(false);
    ShieldCells->ClearInstances();
    Shield->SetVisibility(false);
    Strike->SetVisibility(false);
    for (auto& Plume : Plumes) Plume->SetVisibility(false);
    Tracers->ClearInstances();
    for (auto& Shards : Shrapnel) Shards->ClearInstances();
    Fragments.Reset();
}

void AFlightSector::FireLaser(const FVector& Start, const FVector& End, EFlightImpact Impact)
{
    ClearCombatFX();
    ImpactNormal = (Start - End).GetSafeNormal();
    bShieldBreak = Impact == EFlightImpact::ShieldBreak;
    bShieldStrike = bShieldBreak || Impact == EFlightImpact::Shield;
    bDetonating = Impact == EFlightImpact::Destruction;
    BurstCenter = bDetonating ? End : End + ImpactNormal * (bShieldStrike ? 465. : 260.);
    Shield->SetVisibility(bShieldStrike);
    CastChecked<UMaterialInstanceDynamic>(Shield->GetMaterial(0))->SetVectorParameterValue(
        TEXT("Hit"), DirectionColor(ImpactNormal));
    const FLinearColor Color = bShieldStrike ? FLinearColor(.07f,.52f,1.f) : FLinearColor(1.f,.24f,.024f);
    FlashPower = bDetonating ? 39000.f : 4200.f;
    Flash->SetLightColor(Color);
    auto* Surface = CastChecked<UMaterialInstanceDynamic>(Strike->GetMaterial(0));
    Surface->SetVectorParameterValue(TEXT("Tint"), Color);
    Surface->SetScalarParameterValue(TEXT("Kill"), bDetonating ? 1.f : 0.f);

    // Independent fans of related velocities read as jets from separate ruptures.
    FRandomStream Random(7319 + ++ShotIndex);
    FVector U, V;
    ImpactNormal.FindBestAxisVectors(U, V);
    const int32 Fans = bDetonating ? 11 : (bShieldBreak ? 8 : (bShieldStrike ? 3 : 5));
    const float Phase = Random.FRandRange(0.f, 2.f * PI);
    for (int32 Fan = 0; Fan < Fans; ++Fan)
    {
        const float Angle = Phase + Fan * 2.f * PI / Fans + Random.FRandRange(-.35f,.35f);
        const FVector Across = U * FMath::Cos(Angle) + V * FMath::Sin(Angle);
        const FVector Direction = (Across + ImpactNormal * Random.FRandRange(bDetonating ? -.75f : .12f, .84f)).GetSafeNormal();
        const float Speed = Random.FRandRange(.48f,1.f) * (bDetonating ? 9300.f : 4100.f);
        const float Delay = bDetonating && Fan % 3 == 1 ? Random.FRandRange(.09f,.18f) : 0.f;
        const FVector Origin = BurstCenter + Across * (bDetonating ? 145. : 15.);
        const int32 Count = Random.RandRange(4, bDetonating ? 17 : 9);
        for (int32 I = 0; I < Count; ++I)
        {
            const FVector Velocity = (Direction + Random.VRand() * (I % 3 ? .13 : .47)) * Speed * Random.FRandRange(.32f,1.2f);
            const float Life = Random.FRandRange(.42f,1.f) * (bDetonating ? 1.17f : .38f);
            Fragments.Add(FEjecta{Origin, Velocity, Delay + static_cast<float>(Random.FRandRange(0.,.034)), Life,
                static_cast<float>(Random.FRandRange(7.,20.)), static_cast<float>(Random.FRandRange(.021,.071))});
        }
    }
    UpdateCombatFX(0.f);
}

void AFlightSector::TrackLaser(const FVector& Start, const FVector& HullRight)
{
    if (PulseAge >= .18f) return;
    const FVector Target = bDetonating ? BurstCenter : TargetPosition();
    const FVector Delta = Target - Start;
    const double Distance = Delta.Size();
    const double Radius = bShieldStrike && !(bShieldBreak && PulseAge >= .09f) ? 465. : 260.;
    for (auto& Beam : Beams) Beam->SetVisibility(Distance > Radius);
    if (Distance <= Radius) return;
    const FVector Path = Delta * (1. - Radius / Distance);
    // Keep a consistent core and halo even when looking nearly down the beam.
    auto* PC = GetWorld()->GetFirstPlayerController();
    if (!PC || !PC->PlayerCameraManager) return;
    const FVector Eye = PC->PlayerCameraManager->GetCameraLocation();
    // Both banks follow the hull's roll and converge at the original aim point.
    for (int32 I = 0; I < Beams.Num(); ++I)
    {
        const FVector Offset = HullRight * (I ? 102. : -102.);
        const FVector Ray = Path - Offset;
        const FQuat Facing = FRotationMatrix::MakeFromXZ(Ray, Eye - Start - Offset).ToQuat();
        Beams[I]->SetWorldTransform(FTransform(Facing, Start + Offset + Ray * .5, FVector(Ray.Size() * .01, .49, 1.)));
    }
    MuzzleLight->SetWorldLocation(Start + Path.GetSafeNormal() * 194.);
}

void AFlightSector::ScatterShield(float Age)
{
    // Sample the same hex lattice as M_Shield and lift its cells off the
    // spherical cap. A fixed seed keeps each piece's axis stable over time.
    const FVector U = FVector::CrossProduct(ImpactNormal, FMath::Abs(ImpactNormal.Z) < .94 ?
        FVector::UpVector : FVector::RightVector).GetSafeNormal();
    const FVector V = FVector::CrossProduct(ImpactNormal, U);
    FRandomStream Random(375 + ShotIndex);
    const bool bNew = ShieldCells->GetInstanceCount() == 0;
    ParticleTransforms.Reset();
    for (int32 Row = -4; Row <= 4; ++Row)
    {
        for (int32 Col = -4; Col <= 4; ++Col)
        {
            const FVector Offset = (U * (Col + .5 * (Row & 1)) + V * (.8660254 * Row)) / 4.15;
            const double R = Offset.Size();
            if (R > .88 || R < .36) continue;
            const FVector Normal = Offset + ImpactNormal * FMath::Sqrt(1. - R*R);
            const double T = FMath::Max(0., Age - .063 * R);
            const FVector Drift = (Normal + Offset) * Random.FRandRange(630.,1430.) + Random.VRand() * 335.;
            const FVector Pos = TargetPosition() + Normal * 465. + Drift * T;
            const FQuat Spin(Random.VRand(), T * Random.FRandRange(-15.,15.));
            const FQuat Rest = FRotationMatrix::MakeFromZX(Normal,U).ToQuat();
            const double Scale = 1.12 * (1.-.94*FMath::SmoothStep(.11,.41,T));
            ParticleTransforms.Emplace(Spin * Rest, Pos, FVector(Scale));
            if (!bNew)
                ShieldCells->SetCustomDataValue(ParticleTransforms.Num()-1, 0,
                    FMath::SmoothStep(0.,.04,T) * (1.-FMath::SmoothStep(.06,.32,T)), false);
        }
    }
    if (bNew) ShieldCells->AddInstances(ParticleTransforms, false, true, false);
    else ShieldCells->BatchUpdateInstancesTransforms(0, ParticleTransforms, true, true, true);
}

void AFlightSector::UpdateCombatFX(float Age)
{
    PulseAge = Age;
    if (Age >= (bDetonating ? 2.4f : .41f))
    {
        ClearCombatFX();
        return;
    }
    auto* PC = GetWorld()->GetFirstPlayerController();
    if (!PC || !PC->PlayerCameraManager) return;
    const FVector Eye = PC->PlayerCameraManager->GetCameraLocation();
    const bool bAtShield = bShieldStrike && !(bShieldBreak && Age >= .09f);
    const FVector Contact = bDetonating ? BurstCenter : TargetPosition() + ImpactNormal * (bAtShield ? 465. : 260.);
    Flash->SetWorldLocation(Contact);
    Flash->SetIntensity(FlashPower * FMath::Exp(-Age * (bDetonating ? 8.f : 17.f)));
    MuzzleLight->SetIntensity(930.f * FMath::Exp(-Age * 26.f));
    auto SetAge = [](UStaticMeshComponent* Effect, float T)
    {
        Effect->SetVisibility(T >= 0.f && T < 1.f);
        if (Effect->IsVisible())
            CastChecked<UMaterialInstanceDynamic>(Effect->GetMaterial(0))->SetScalarParameterValue(TEXT("Age"), T);
    };
    for (auto& Beam : Beams) SetAge(Beam, Age / .18f);
    if (bShieldStrike)
    {
        Shield->SetWorldLocation(TargetPosition());
        SetAge(Shield, Age / (bShieldBreak ? .23f : .38f));
        if (bShieldBreak) ScatterShield(Age);
    }
    const FVector Right = PC->PlayerCameraManager->GetCameraRotation().RotateVector(FVector::RightVector);
    const FQuat View = FRotationMatrix::MakeFromZX(Eye - Contact, Right).ToQuat();
    const float Span = bDetonating ? 12.f + 45.f * FMath::Sqrt(Age) : (bShieldStrike ? 6.f : 8.f);
    Strike->SetWorldTransform(FTransform(View, Contact, FVector(Span, Span, 1.)));
    SetAge(Strike, Age / (bDetonating ? .59f : .24f));

    const bool bNewTracers = Tracers->GetInstanceCount() == 0;
    bool bTracersRemaining = false;
    ParticleTransforms.Reset();
    for (int32 I = 0; I < Fragments.Num(); ++I)
    {
        const FEjecta& Piece = Fragments[I];
        const float T = Age - Piece.Delay;
        bTracersRemaining |= T < Piece.Lifetime;
        const FVector Tip = Piece.Origin + Piece.Velocity * FMath::Clamp(T, 0.f, Piece.Lifetime);
        const float Heat = (1.f - T / Piece.Lifetime) * FMath::SmoothStep(270., 740., FVector::Dist(Eye, Tip));
        const FVector Axis = Piece.Velocity.GetSafeNormal();
        const double Length = 24. + Piece.Velocity.Size() * FMath::Min(FMath::Max(T,0.f),Piece.TrailSeconds) * FMath::Max(Heat,0.f);
        const bool bLive = T >= 0.f && Heat > 0.f;
        ParticleTransforms.Emplace(FRotationMatrix::MakeFromXZ(Axis, Eye - Tip).ToQuat(),
            Tip - Axis * (.5 * Length), bLive ? FVector(Length * .01, Piece.Size * .01, 1.) : FVector(.0001));
        if (!bNewTracers) Tracers->SetCustomDataValue(I, 0, bLive ? (bShieldStrike ? -Heat : Heat) : 0.f, false);
    }
    if (!bTracersRemaining)
    {
        if (!bNewTracers) Tracers->ClearInstances();
        Fragments.Reset();
    }
    else if (bNewTracers) Tracers->AddInstances(ParticleTransforms, false, true, false);
    else Tracers->BatchUpdateInstancesTransforms(0, ParticleTransforms, true, true, true);

    if (!bDetonating) return;
    // Slower, rotating slivers stay visible after the fast tracers burn out.
    FRandomStream Random(1203 + ShotIndex);
    for (auto& Shards : Shrapnel)
    {
        const bool bNewShrapnel = Shards->GetInstanceCount() == 0;
        ParticleTransforms.Reset();
        for (int32 I = 0; I < 11; ++I)
        {
            const FVector Direction = Random.VRand();
            const FVector Position = BurstCenter + Direction * (156. + Age * Random.FRandRange(620.f,2930.f));
            const FQuat Rotation(Random.VRand(), Random.FRandRange(0.f,6.f) + Age * Random.FRandRange(-11.f,11.f));
            const float Fade = 1.f - FMath::SmoothStep(1.1f, 2.4f, Age);
            const float Size = FMath::Max(.001f, Random.FRandRange(.48f,1.74f) * Fade *
                float(FMath::SmoothStep(240., 620., FVector::Dist(Eye, Position))));
            ParticleTransforms.Emplace(Rotation, Position, FVector(Size));
            const float Heat = FMath::Max(0.f, 1.f - Age * Random.FRandRange(.65f,1.63f));
            if (!bNewShrapnel) Shards->SetCustomDataValue(I, 0, Heat, false);
        }
        if (bNewShrapnel) Shards->AddInstances(ParticleTransforms, false, true, false);
        else Shards->BatchUpdateInstancesTransforms(0, ParticleTransforms, true, true, true);
    }
    for (int32 I = 0; I < Plumes.Num(); ++I)
    {
        auto* Plume = Plumes[I].Get();
        const float T = (Age - I * .026f) / Random.FRandRange(1.21f,2.1f);
        const FVector Direction = Random.VRand();
        const float Width = Random.FRandRange(16.f,29.f) * FMath::Sqrt(FMath::Max(0.f,T) * 2.8f + .14f);
        const FVector Center = BurstCenter + Direction * (I ? 335. + T * 1060. : 0.);
        const FQuat Roll(FVector::UpVector, I * 2.4 + T * .62);
        Plume->SetWorldTransform(FTransform(View * Roll, Center, FVector(Width, Width * .82, 1.)));
        SetAge(Plume, T);
    }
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
    if (PulseAge < 3.f) UpdateCombatFX(PulseAge + DeltaSeconds);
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
    else if (Pilot && ((SmokeStep >= 2 && SmokeStep <= 6) || (SmokeStep >= 25 && SmokeStep <= 29)))
    {
        const bool bClose = SmokeStep >= 25;
        const int32 Phase = SmokeStep - (bClose ? 25 : 2);
        const bool bFiring = Beams.Num() == 2 && Beams[0]->IsVisible() && Beams[1]->IsVisible();
        const bool bFragments = ShieldCells->GetInstanceCount() > 0;
        if (Phase == 0 && bFiring && Shield->IsVisible() && !bShieldBreak && PulseAge >= .083f)
        {
            if (!bClose)
            {
                PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::Tab, IE_Released, 0.f));
                PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::SpaceBar, IE_Released, 0.f));
            }
            Capture(bClose ? TEXT("CloseShield.png") : TEXT("Impact.png"));
            ++SmokeStep;
        }
        else if (Phase == 1 && bShieldBreak && bFragments && PulseAge >= .1f && PulseAge < .21f)
        {
            Capture(bClose ? TEXT("CloseBreak.png") : TEXT("ShieldBreak.png"));
            ++SmokeStep;
        }
        else if (Phase == 2 && bFiring && !bShieldStrike && !bFragments && !bDetonating &&
                 Tracers->GetInstanceCount() > 0 && PulseAge >= .08f)
        {
            Capture(bClose ? TEXT("CloseHull.png") : TEXT("HullHit.png"));
            ++SmokeStep;
        }
        else if (Phase == 3 && Pilot->KillCount() == 1 && bDetonating &&
                 Shrapnel[0]->GetInstanceCount() > 0 && PulseAge >= (bClose ? .24f : .2f))
        {
            Capture(bClose ? TEXT("CloseBlast.png") : TEXT("Destruction.png"));
            ++SmokeStep;
        }
        else if (Phase == 4 && bDetonating && PulseAge >= (bClose ? .94f : .6f))
        {
            Capture(bClose ? TEXT("CloseSmoke.png") : TEXT("Debris.png"));
            ++SmokeStep;
        }
    }
    else if (PC && SmokeStep == 7 && TimeInFlight > 9.f)
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::W, IE_Pressed, 1.f));
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::LeftShift, IE_Pressed, 1.f));
        SmokeStep = 8;
    }
    else if (Pilot && SmokeStep == 8 && TimeInFlight > 11.5f)
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::W, IE_Released, 0.f));
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::LeftShift, IE_Released, 0.f));
        if (Pilot->SpeedMetres() > 70.f && Pilot->GetActorLocation().X > 9000.)
        {
            Capture(TEXT("Boost.png"));
            SmokeStep = 9;
        }
        else SmokeStep = -1;
    }
    else if (Pilot && SmokeStep == 9 && TimeInFlight > 14.f && Pilot->SpeedMetres() < 1.f)
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::C, IE_Pressed, 1.f));
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::H, IE_Pressed, 1.f));
        SmokeStep = 10;
    }
    else if (Pilot && SmokeStep == 10 && TimeInFlight > 15.f && Pilot->IsInspecting() && Pilot->IsHUDHidden())
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::C, IE_Released, 0.f));
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::H, IE_Released, 0.f));
        Capture(TEXT("Waymark.png"));
        SmokeStep = 11;
    }
    else if (Pilot && SmokeStep == 11 && TimeInFlight > 21.f && Pilot->KillCount() == 1 && Enemy->IsVisible())
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::R, IE_Pressed, 1.f));
        SmokeStep = 12;
    }
    else if (SmokeStep == 12 && Pilot && TimeInFlight > 22.f)
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::R, IE_Released, 0.f));
        if (Pilot->KillCount() != 0 || Pilot->IsInspecting() || Pilot->IsHUDHidden() || Pilot->HasWaypoint() ||
            !Pilot->GetActorLocation().IsNearlyZero() || !Enemy->IsVisible())
            SmokeStep = -1;
        else
        {
            PC->InputKey(FInputKeyEventArgs::CreateSimulated(EKeys::H, IE_Pressed, 1.f));
            SmokeStep = 13;
        }
    }
    else if (Pilot && SmokeStep >= 13 && SmokeStep < 23)
    {
        static const FKey Stops[] = {EKeys::One, EKeys::Two, EKeys::Three, EKeys::Four, EKeys::Five};
        static const TCHAR* Photos[] = {TEXT("Docks.png"), TEXT("Channel.png"), TEXT("Wreck.png"),
            TEXT("Gate.png"), TEXT("Aegis.png")};
        const int32 Index = (SmokeStep - 13) / 2;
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
    // Review the same encounter from close range with the HUD still hidden.
    // Reuse real targeting, damage and effect timing throughout the pass.
    else if (Pilot && SmokeStep == 23 && TimeInFlight > 35.f)
    {
        Pilot->TourPose(FVector(6200.,-900.,-420.), FRotator(12.,-33.,0.));
        ++SmokeStep;
    }
    else if (Pilot && SmokeStep == 24 && TimeInFlight > 35.3f)
    {
        Pilot->SelectTarget();
        Pilot->ToggleFire();
        ++SmokeStep;
    }
    if (TimeInFlight > 43.f)
    {
        bTest = false;
        const bool bDebrisRemaining = Shrapnel.ContainsByPredicate(
            [](const auto& Batch) { return Batch->GetInstanceCount() != 0; });
        if (bAssetsReady && SmokeStep == 30 && !bDetonating && !bDebrisRemaining)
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
