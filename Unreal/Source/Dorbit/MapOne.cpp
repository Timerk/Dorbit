#include "FlightSector.h"
#include "FlightPilot.h"
#include "Components/BoxComponent.h"
#include "Components/InstancedStaticMeshComponent.h"
#include "Components/PointLightComponent.h"
#include "Components/SphereComponent.h"
#include "Dom/JsonObject.h"
#include "Engine/StaticMesh.h"
#include "Engine/World.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Misc/FileHelper.h"
#include "Serialization/JsonSerializer.h"

DEFINE_LOG_CATEGORY_STATIC(LogMapOne, Log, All);

namespace
{
using FValues = TArray<TSharedPtr<FJsonValue>>;

FVector Axes(const FVector& V)
{
    return FVector(-V.Z, V.X, V.Y);
}

FVector Triple(const FValues& A, int32 At = 0)
{
    return FVector(A[At]->AsNumber(), A[At + 1]->AsNumber(), A[At + 2]->AsNumber());
}

FTransform Pose(const FValues& A)
{
    // Geometry is already converted. Conjugate the Godot basis by the same
    // change of axes, including the scale of each column and the forward flip.
    return FTransform(FMatrix(-Axes(Triple(A, 9)), Axes(Triple(A, 3)), Axes(Triple(A, 6)),
                             AFlightSector::MapPoint(Triple(A))));
}

void Obstacle(UShapeComponent* Shape, const FVector& Position)
{
    Shape->SetWorldLocation(Position);
    Shape->SetCollisionProfileName(TEXT("BlockAll"));
    Shape->SetGenerateOverlapEvents(false);
    Shape->RegisterComponent();
}

constexpr double StageScale = 100.;
}

FVector AFlightSector::MapPoint(const FVector& GodotMetres)
{
    // Keep the Waymark's Godot departure point at Unreal world zero.
    return Axes(GodotMetres - FVector(0, 0, 45)) * StageScale;
}

void AFlightSector::BuildField()
{
    FString Json;
    TSharedPtr<FJsonObject> Map;
    const FString Path = FPaths::ProjectContentDir() / TEXT("Trial/Data/map1.json");
    if (!FFileHelper::LoadFileToString(Json, *Path) ||
        !FJsonSerializer::Deserialize(TJsonReaderFactory<>::Create(Json), Map) || !Map ||
        !Map->HasField(TEXT("groups")) || !Map->HasField(TEXT("clouds")) || !Map->HasField(TEXT("boxes")) || !Map->HasField(TEXT("spheres")))
    {
        UE_LOG(LogMapOne, Error, TEXT("Missing or invalid Map One layout at %s"), *Path);
        bAssetsReady = false;
        return;
    }
    for (const auto& Entry : Map->GetArrayField(TEXT("boxes")))
    {
        const auto Box = Entry->AsObject();
        auto* Collider = NewObject<UBoxComponent>(this);
        Collider->InitBoxExtent(Axes(Triple(Box->GetArrayField(TEXT("size")))).GetAbs() * 50.);
        Obstacle(Collider, MapPoint(Triple(Box->GetArrayField(TEXT("position")))));
    }
    for (const auto& Entry : Map->GetArrayField(TEXT("spheres")))
    {
        const auto Sphere = Entry->AsObject();
        auto* Collider = NewObject<USphereComponent>(this);
        Collider->InitSphereRadius(Sphere->GetNumberField(TEXT("radius")) * StageScale);
        Obstacle(Collider, MapPoint(Triple(Sphere->GetArrayField(TEXT("position")))));
    }

    const FVector Origin = MapPoint(FVector::ZeroVector);
    int32 Count = 0;
    for (const auto& Entry : Map->GetArrayField(TEXT("groups")))
    {
        const auto Group = Entry->AsObject();
        const FString Name = Group->GetStringField(TEXT("mesh"));
        const FString Kind = Group->GetStringField(TEXT("kind"));
        const FValues& Items = Group->GetArrayField(TEXT("instances"));
        const bool bBelt = Kind == TEXT("belt");
        const bool bPhysical = Kind == TEXT("physical");
        const bool bFreight = Kind == TEXT("freight");
        const FValues* Extra = nullptr;
        if ((bPhysical || bFreight || bBelt) &&
            (!Group->TryGetArrayField(bPhysical ? TEXT("radii") : bFreight ? TEXT("runs") : TEXT("shades"), Extra)
             || Extra->Num() != Items.Num()))
        {
            bAssetsReady = false;
            return;
        }
        // Nanite selects the visible detail, even for the orbiting belt. The
        // coarse source proxies share the bounds and pose of their near meshes.
        FString Geometry = Name;
        if (bBelt || Kind == TEXT("rubble")) Geometry.RemoveFromEnd(TEXT("Far"));
        const FString Asset = FString::Printf(TEXT("/Game/Trial/%s.%s"), *Geometry, *Geometry);
        UStaticMesh* Mesh = LoadObject<UStaticMesh>(nullptr, *Asset);
        if (!Mesh || Items.IsEmpty())
        {
            UE_LOG(LogMapOne, Error, TEXT("Missing mesh or empty group %s"), *Name);
            bAssetsReady = false;
            continue;
        }
        TArray<FTransform> Instances;
        Instances.Reserve(Items.Num());
        UMaterialInterface* OpaqueRock = nullptr;
        if (bPhysical || bBelt)
        {
            const FString Solid = FString::Printf(TEXT("/Game/Trial/M_Solid_%s.M_Solid_%s"), *Geometry, *Geometry);
            OpaqueRock = LoadObject<UMaterialInterface>(nullptr, *Solid);
            bAssetsReady &= OpaqueRock != nullptr;
        }
        for (int32 I = 0; I < Items.Num(); ++I)
        {
            const FValues& Values = Items[I]->AsArray();
            if (Values.Num() != 12)
            {
                bAssetsReady = false;
                return;
            }
            const FTransform T = Pose(Values);
            ++Count;
            const bool bTurn = Kind == TEXT("lane") && T.GetScale3D().Y < 40.;
            if (bFreight || bPhysical || bTurn)
            {
                auto* Part = Model(*Name, FVector::ZeroVector, 1.);
                Part->SetWorldTransform(T);
                if (bTurn)
                {
                    if (auto* Surface = Part->CreateDynamicMaterialInstance(0)) Passage.Add(Surface);
                    Spinning.Add(Part);
                }
                else if (bPhysical)
                {
                    Part->SetMaterial(0, OpaqueRock);
                    auto* Sphere = NewObject<USphereComponent>(this);
                    Sphere->InitSphereRadius((*Extra)[I]->AsNumber() * StageScale);
                    Obstacle(Sphere, T.GetLocation());
                    Spinning.Add(Part);
                    Rocks.Add(Sphere);
                }
                else
                {
                    const FValues& Run = (*Extra)[I]->AsArray();
                    if (Run.Num() != 5)
                    {
                        bAssetsReady = false;
                        return;
                    }
                    FVector Start = T.GetLocation();
                    Start.X = Origin.X - StageScale * Run[0]->AsNumber();
                    Runs.Add({Part, Start, Origin.X - StageScale * Run[1]->AsNumber(), Run[2]->AsNumber(),
                              Run[3]->AsNumber(), Run[4]->AsNumber()});
                }
                continue;
            }
            if (Kind == TEXT("gate"))
            {
                GateCenter = T.GetLocation();
                auto* Aperture = Model(TEXT("/Engine/BasicShapes/Plane.Plane"), GateCenter, 25.2);
                Aperture->SetWorldRotation(FRotationMatrix::MakeFromZ(T.GetUnitAxis(EAxis::X)).Rotator());
                Aperture->SetCastShadow(false);
                auto* Energy = LoadObject<UMaterialInterface>(nullptr, TEXT("/Game/Trial/M_Aperture.M_Aperture"));
                Aperture->SetMaterial(0, Energy);
                bAssetsReady &= Energy != nullptr;
                for (int32 Side : {-1, 1})
                    Lamp(GateCenter + T.GetUnitAxis(EAxis::X) * (Side * 515.), FLinearColor(.025f,.72f,1.f), 3100, 90000);
            }
            if (Kind == TEXT("wreck"))
            {
                for (FVector Light : {FVector(2.23,5.25,15.41), FVector(-38.4,-6.93,10.82), FVector(82,-6,20.73)})
                {
                    const FVector Breach = T.TransformPosition(Axes(Light) * StageScale);
                    Lamp(Breach, FLinearColor(1.f,.31f,.08f), 5800, 185000);
                    Beacon(Breach, FLinearColor(1.f,.26f,.046f), 9.f);
                }
                // Coolant escapes from two breaks in the outer plating. The
                // volume follows the wreck frame, including its roll and scale.
                auto Vent = [this, &T](FVector Port, FVector Outflow, FLinearColor Hue)
                {
                    const FVector P = T.TransformPosition(Axes(Port) * StageScale);
                    const FVector Flow = T.TransformVector(Axes(Outflow) * StageScale);
                    const FVector Axis = Flow.GetSafeNormal();
                    const double Length = Flow.Size();
                    auto* Jet = Glow(TEXT("/Engine/BasicShapes/Sphere.Sphere"), Hue, TEXT("M_Vent"));
                    Jet->SetWorldTransform(FTransform(Axis.Rotation(), P + Flow * .5,
                        FVector(1.,.4,.4) * (Length / StageScale)));
                    if (auto* Steam = Cast<UMaterialInstanceDynamic>(Jet->GetMaterial(0)))
                    {
                        Steam->SetScalarParameterValue(TEXT("Extent"), Length);
                        Steam->SetVectorParameterValue(TEXT("Axis"), FLinearColor(Axis.X, Axis.Y, Axis.Z));
                    }
                };
                Vent(FVector(-55.9,-10.9,14.2), FVector(-52,-24,31), FLinearColor(.45f,.85f,1.35f));
                Vent(FVector(-39.9,9.4,15.7), FVector(-33,4,43), FLinearColor(1.f,.44f,.14f));
            }
            Instances.Add(T);
        }
        if (Instances.IsEmpty()) continue;
        auto* Batch = NewObject<UInstancedStaticMeshComponent>(this);
        Batch->SetStaticMesh(Mesh);
        Batch->SetCollisionEnabled(ECollisionEnabled::NoCollision);
        Batch->SetGenerateOverlapEvents(false);
        if (Kind == TEXT("lane") || Kind == TEXT("rubble") || Kind == TEXT("wreck"))
        {
            for (int32 Slot = 0; Slot < Batch->GetNumMaterials(); ++Slot)
            {
                if (auto* Surface = Batch->CreateDynamicMaterialInstance(Slot))
                    Passage.Add(Surface);
                else
                    bAssetsReady = false;
            }
        }
        Batch->SetCastShadow(!bBelt && Kind != TEXT("debris") && Kind != TEXT("markings") && Kind != TEXT("rubble"));
        if (bBelt)
        {
            Batch->SetMaterial(0, OpaqueRock);
            Batch->SetWorldLocation(Origin);
            Batch->SetNumCustomDataFloats(1);
            Rings.Emplace(Batch, Group->GetNumberField(TEXT("speed")));
        }
        Batch->AddInstances(Instances, false, true, false);
        if (bBelt)
        {
            for (int32 I = 0; I < Instances.Num(); ++I)
                Batch->SetCustomDataValue(I, 0, (*Extra)[I]->AsNumber(), false);
        }
        Batch->RegisterComponent();
    }

    // Only the opening Sentinel participates in the local combat exercise.
    auto Traffic = [this](const TCHAR* Name, FVector Home, double Scale)
    {
        auto* Ship = Model(Name, MapPoint(Home), Scale);
        Patrol.Emplace(Ship, Ship->GetComponentTransform());
    };
    Traffic(TEXT("Scout"), FVector(-26,65,-624), 1.);
    Traffic(TEXT("Scout"), FVector(100,33,-697), 1.);
    Traffic(TEXT("Heavy"), FVector(1660,367,-1530), 1.5);
    Traffic(TEXT("Sentinel"), FVector(-1110,286,-1290), 1.15);
    for (const FVector& Arm : {FVector(290,0,0), FVector(0,290,0)})
    {
        for (int32 Side : {-1,1})
        {
            const FVector Feed = MapPoint(FVector(1800,350,-1718) + Side * Arm);
            Lamp(Feed, FLinearColor(1.f,.095f,.013f), 10800, 380000);
            Beacon(Feed, FLinearColor(1.f,.049f,.008f), 100.f);
        }
    }

    // The exported dust sheets have depth so the view through them changes in flight.
    auto* CloudMaterial = LoadObject<UMaterialInterface>(nullptr, TEXT("/Game/Trial/M_Dust.M_Dust"));
    bAssetsReady &= CloudMaterial != nullptr;
    for (const auto& Entry : Map->GetArrayField(TEXT("clouds")))
    {
        if (!CloudMaterial) break;
        const auto Bank = Entry->AsObject();
        const FVector Centre = MapPoint(Triple(Bank->GetArrayField(TEXT("position"))));
        const FVector Radii = Axes(Triple(Bank->GetArrayField(TEXT("radius")))).GetAbs() * StageScale;
        const float Density = Bank->GetNumberField(TEXT("density"));
        auto* Shell = Model(TEXT("/Engine/BasicShapes/Sphere.Sphere"), Centre, 1.);
        Shell->SetWorldScale3D(Radii / 50.);
        Shell->SetCastShadow(false);
        auto* Cloud = Shell->CreateDynamicMaterialInstance(0, CloudMaterial);
        Cloud->SetVectorParameterValue(TEXT("Centre"), FLinearColor(Centre.X, Centre.Y, Centre.Z));
        Cloud->SetVectorParameterValue(TEXT("Radii"), FLinearColor(Radii.X, Radii.Y, Radii.Z));
        Cloud->SetVectorParameterValue(TEXT("Tint"), FLinearColor(.009f,.042f,.096f) * Density);
    }
    bAssetsReady &= Rocks.Num() == 24 && Runs.Num() == 10 && Rings.Num() == 3 && !GateCenter.IsNearlyZero();
    UE_LOG(LogMapOne, Display, TEXT("Map One: %d placements, %d solid asteroids, %d active sleds"),
           Count, Rocks.Num(), Runs.Num());
}

void AFlightSector::UpdateField()
{
    auto* PC = GetWorld()->GetFirstPlayerController();
    if (const auto* Pilot = PC ? Cast<AFlightPilot>(PC->GetPawn()) : nullptr)
    {
        const FVector Hull = Pilot->GetActorLocation();
        const FVector End = Pilot->HasTarget() ? TargetPosition() : Hull;
        for (UMaterialInstanceDynamic* Surface : Passage)
        {
            Surface->SetVectorParameterValue(TEXT("Hull"), FLinearColor(Hull.X, Hull.Y, Hull.Z));
            Surface->SetVectorParameterValue(TEXT("EndPoint"), FLinearColor(End.X, End.Y, End.Z));
        }
    }
    for (const auto& Run : Runs)
    {
        const double Leg = Run.Duration + 1.6;
        const double T = FMath::Fmod(TimeInFlight + Run.Offset, Leg * 2.);
        const double Alpha = FMath::SmoothStep(0., Run.Duration, FMath::Fmod(T, Leg));
        FVector Location = Run.Start;
        Location.X = FMath::Lerp(Run.Start.X, Run.EndX, T < Leg ? Alpha : 1. - Alpha);
        Location.Z += 2.44 * FMath::Sin(2.7 * TimeInFlight + Run.Phase);
        Run.Sled->SetWorldLocation(Location);
    }
    for (const auto& Ring : Rings)
        Ring.Key->SetWorldRotation(FRotator(0, -FMath::RadiansToDegrees(Ring.Value * TimeInFlight), 0));
    for (int32 I = 0; I < Patrol.Num(); ++I)
    {
        const double A = TimeInFlight * (.24 + I * .03) + 1.3 * I;
        const FVector Delta(1800 * FMath::Cos(A), 1800 * FMath::Sin(A), 480 * FMath::Sin(A * 2.));
        Patrol[I].Key->SetWorldLocationAndRotation(Patrol[I].Value.GetLocation() + Delta,
            FRotator(6. * FMath::Cos(2. * A), FMath::RadiansToDegrees(A) + 90., -12.));
    }
}

void AFlightSector::CheckField()
{
    // Query the live scene after physics registration. Use each body's own
    // radius so the ray starts clear even on the largest basalt fragment.
    for (USphereComponent* Rock : Rocks)
    {
        const FVector P = Rock->GetComponentLocation();
        const FVector D(0., 0., Rock->GetScaledSphereRadius() + 10.);
        FHitResult Hit;
        if (!GetWorld()->LineTraceSingleByChannel(Hit, P + D, P, ECC_Visibility) || Hit.GetComponent() != Rock)
        {
            UE_LOG(LogMapOne, Error, TEXT("Asteroid at %s returned %s"), *P.ToString(), *GetNameSafe(Hit.GetComponent()));
            bAssetsReady = false;
        }
    }
}

void AFlightSector::Visit(AFlightPilot* Pilot, int32 Stop)
{
    struct FView { FVector From; FVector To; };
    static const FView Views[] = {
        {{-38, 6, 36}, {-38, 12, -274}},
        {{0, 21, -346}, {0, 78, -881}},
        {{80, 40, -548}, {196, 18, -742}},
        {{-18, 122, -853}, {0, 120, -900}},
        {{1710, 406, -1550}, {1800, 350, -1958}},
    };
    if (!Pilot || Stop < 1 || Stop > UE_ARRAY_COUNT(Views)) return;
    const auto& View = Views[Stop - 1];
    const FVector Location = MapPoint(View.From);
    if (GetWorld()->OverlapBlockingTestByChannel(Location, FQuat::Identity, ECC_Pawn, FCollisionShape::MakeSphere(220.f),
        FCollisionQueryParams(SCENE_QUERY_STAT(TourArrival), false, Pilot)))
    {
        UE_LOG(LogMapOne, Error, TEXT("Tour stop %d is obstructed"), Stop);
        return;
    }
    Pilot->TourPose(Location, (MapPoint(View.To) - Location).Rotation());
    LastStop = Location;
    TourStop = Stop;
}
