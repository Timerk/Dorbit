#include "FlightSector.h"

#include "FlightPilot.h"
#if WITH_EDITOR
#include "AssetCompilingManager.h"
#endif
#include "Camera/PlayerCameraManager.h"
#include "Components/BoxComponent.h"
#include "Components/DirectionalLightComponent.h"
#include "Components/InstancedStaticMeshComponent.h"
#include "Components/PointLightComponent.h"
#include "Components/SkyLightComponent.h"
#include "Dom/JsonObject.h"
#include "Engine/StaticMesh.h"
#include "Engine/World.h"
#include "GameFramework/PlayerController.h"
#include "InputKeyEventArgs.h"
#include "Kismet/KismetSystemLibrary.h"
#include "Materials/MaterialInstanceDynamic.h"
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
    GetWorld()->SpawnActor<AFlightSector>();
    Super::StartPlay();
#if WITH_EDITOR
    // The editor's -game mode may still be compiling the just-loaded materials.
    // Wait before the first frame so ships never start in the default gray material.
    FAssetCompilingManager::Get().FinishAllCompilation();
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

void AFlightSector::BuildStation()
{
    // Fly alongside the apron. The gap between the towers stays clear of the asteroid belt.
    const FVector Origin(10500, 25600, -4200);
    Model(TEXT("Outpost"), Origin, 1.0);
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
}

void AFlightSector::BuildField()
{
    FRandomStream Random(7301);
    for (int32 Variant = 0; Variant < 3; ++Variant)
    {
        UStaticMesh* Rock = TrialAsset<UStaticMesh>(*FString::Printf(TEXT("Rock%d"), Variant));
        if (!Rock)
        {
            bAssetsReady = false;
            continue;
        }
        auto* Belt = NewObject<UInstancedStaticMeshComponent>(this);
        Belt->SetStaticMesh(Rock);
        Belt->SetCollisionProfileName(TEXT("BlockAll"));
        Belt->SetCollisionEnabled(ECollisionEnabled::QueryOnly);
        Belt->SetGenerateOverlapEvents(false);
        const double Radius = FMath::Max(1., Rock->GetBounds().SphereRadius);
        for (int32 I = 0; I < 144; ++I)
        {
            // Keep the 60 m launch corridor clear and place distant fragments along an inclined plane.
            const float X = Random.FRandRange(68, 1180);
            const float Y = Random.FRandRange(-640, -55) - .13f * X;
            const float Z = .28f * Y + Random.FRandRange(-60, 94);
            const FVector Position = FVector(X, Y, Z) * 100.;
            const float Size = I % 7 ? Random.FRandRange(105, 520) : Random.FRandRange(820, 2450);
            const FRotator Rotation(Random.FRandRange(-90, 90), Random.FRandRange(0, 360), Random.FRandRange(0, 360));
            Belt->AddInstance(FTransform(Rotation, Position, FVector(Size / Radius)));
        }
        Belt->RegisterComponent();
    }
}

void AFlightSector::BuildSky()
{
    Sky = Model(TEXT("/Engine/BasicShapes/Sphere.Sphere"), FVector::ZeroVector, 24000.);
    Sky->SetCastShadow(false);
    SkySurface = Sky->CreateDynamicMaterialInstance(0, TrialAsset<UMaterialInterface>(TEXT("M_Orbit")));
    auto* Sun = NewObject<UDirectionalLightComponent>(this);
    Sun->SetWorldRotation(FVector(.52,.72,-.46).Rotation());
    Sun->SetLightColor(FLinearColor(1.f,.88f,.72f));
    Sun->SetIntensity(5.2f);
    Sun->RegisterComponent();

    auto* Fill = NewObject<USkyLightComponent>(this);
    Fill->SetIntensity(2.7f);
    Fill->SetLowerHemisphereColor(FLinearColor(.026f,.043f,.074f));
    Fill->RegisterComponent();
    Fill->RecaptureSky();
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
        Sky->SetWorldLocation(Camera);
        SkySurface->SetVectorParameterValue(TEXT("PlanetOffset"),
            DirectionColor(FVector(3400, -1900, 1050) - (Camera * .01).GetClampedToMaxSize(1600.)));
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
        // Check the live physics scene after registration and the first physics ticks.
        TInlineComponentArray<UInstancedStaticMeshComponent*> Belts(this);
        if (Belts.Num() != 3)
        {
            UE_LOG(LogFlightTrial, Error, TEXT("Expected three rock variants, got %d"), Belts.Num());
            bAssetsReady = false;
        }
        for (UInstancedStaticMeshComponent* Belt : Belts)
        {
            FTransform FirstRock;
            const FVector Ray(3200., 0., 0.);
            FHitResult Hit;
            if (!Belt->GetInstanceTransform(0, FirstRock, true) ||
                !GetWorld()->LineTraceSingleByChannel(Hit, FirstRock.GetLocation() + Ray,
                    FirstRock.GetLocation() - Ray, ECC_Visibility) || Hit.GetComponent() != Belt || Hit.Item != 0)
            {
                UE_LOG(LogFlightTrial, Error, TEXT("Missing collision for %s, hit %s instance %d (physics=%d)"),
                    *GetNameSafe(Belt->GetStaticMesh()), *GetNameSafe(Hit.GetComponent()), Hit.Item,
                    int32(Belt->IsPhysicsStateCreated()));
                bAssetsReady = false;
            }
        }
        Capture(TEXT("Approach.png"));
        SmokeStep = 1;
    }
    else if (Pilot && SmokeStep == 1 && TimeInFlight > 3.f)
    {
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
    if (TimeInFlight > 22.f)
    {
        bTest = false;
        if (bAssetsReady && SmokeStep == 10 && Pilot && Pilot->KillCount() == 0 && !Pilot->IsInspecting() &&
            !Pilot->IsHUDHidden() && Pilot->GetActorLocation().IsNearlyZero() && Enemy->IsVisible())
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
