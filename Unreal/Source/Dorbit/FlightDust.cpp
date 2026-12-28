#include "FlightSector.h"
#include "Components/InstancedStaticMeshComponent.h"
#include "Engine/StaticMesh.h"
#include "Materials/MaterialInterface.h"

namespace
{
constexpr int32 ChipCount = 192 * 3;
constexpr int32 MoteCount = 700;

// Tile around the moving camera. Each particle stays in world space while
// visible and crosses the cell boundary only after it has faded to zero.
FVector Relative(const FVector& Anchor, const FVector& Eye, double Span)
{
    auto Wrap = [Span](double D) { return D - Span * FMath::FloorToDouble(D / Span + .5); };
    const FVector D = Anchor - Eye;
    return FVector(Wrap(D.X), Wrap(D.Y), Wrap(D.Z));
}
}

void AFlightSector::BuildDust()
{
    auto Batch = [this](const TCHAR* Name, int32 Count)
    {
        auto* Part = NewObject<UInstancedStaticMeshComponent>(this);
        UStaticMesh* Mesh = LoadObject<UStaticMesh>(nullptr, Name);
        bAssetsReady &= Mesh != nullptr;
        Part->SetStaticMesh(Mesh);
        Part->SetCollisionEnabled(ECollisionEnabled::NoCollision);
        Part->SetGenerateOverlapEvents(false);
        Part->SetCastShadow(false);
        Part->SetCanEverAffectNavigation(false);
        NearField.Init(FTransform(FQuat::Identity, FVector::ZeroVector, FVector(.001)), Count);
        Part->AddInstances(NearField, false, false, false);
        Part->RegisterComponent();
        return Part;
    };
    Grit = Batch(TEXT("/Game/Trial/BasaltFragmentAFar.BasaltFragmentAFar"), ChipCount);
    Dust = Batch(TEXT("/Engine/BasicShapes/Plane.Plane"), MoteCount);
    auto* Surface = LoadObject<UMaterialInterface>(nullptr, TEXT("/Game/Trial/M_Mote.M_Mote"));
    bAssetsReady &= Surface != nullptr;
    Dust->SetMaterial(0, Surface);
    FRandomStream Random(7381);
    for (int32 I = 0; I < ChipCount / 3; ++I)
    {
        const FVector Step(.8191725,.6710436,.5497005);
        const FVector Center = Relative(Step * (I + .5), FVector::ZeroVector, 1.) * 38400.;
        const FQuat Angle = Random.VRand().Rotation().Quaternion();
        double Width = Random.FRandRange(1.35f, 2.45f);
        for (int32 Member = 0; Member < 3; ++Member)
        {
            Seeds.Emplace(Angle, Center + Angle.GetAxisX() * (Member * 735.), FVector(Width, Width * .54, Width * .39));
            Width *= .48;
        }
    }
    for (int32 I = 0; I < MoteCount; ++I)
    {
        const FVector Point = Random.RandPointInBox(FBox(FVector(-7000.), FVector(7000.)));
        Seeds.Emplace(FQuat::Identity, Point, FVector(Random.FRandRange(.45f,1.f)));
    }
}

void AFlightSector::Drift(const FVector& Eye, const FRotator& View, float Seconds)
{
    if (!Dust || !Grit || Seconds <= 0.f) return;
    const FVector Velocity = bHasEye ? (Eye - PreviousEye) / Seconds : FVector::ZeroVector;
    bHasEye = true;
    PreviousEye = Eye;
    DriftSpeed = Velocity.SizeSquared() > FMath::Square(40000.) ? FVector::ZeroVector :
        FMath::Lerp(DriftSpeed, Velocity.GetClampedToMaxSize(12000.), 1. - FMath::Exp(-12. * Seconds));
    const double Speed = DriftSpeed.Size();
    const FVector Forward = View.Vector();
    const double Along = FMath::SmoothStep(14000., 20500., FVector::Distance(Eye, MapPoint(FVector(-38,-8,0))));
    NearField.Reset();
    for (int32 I = 0; I < ChipCount; ++I)
    {
        const FTransform& Seed = Seeds[I];
        const FVector D = Relative(Seed.GetLocation(), Eye, 38400.);
        const double Range = D.Size();
        const double Side = 1. - FVector::DotProduct(D.GetSafeNormal(), Forward);
        const double Fade = Along * FMath::SmoothStep(.019, .089, Side) * FMath::SmoothStep(3200.,6600.,Range) *
            (1.-FMath::SmoothStep(12100.,18800.,Range));
        NearField.Emplace(Seed.GetRotation(), Eye + D, Seed.GetScale3D() * FMath::Max(.0001, Fade));
    }
    Grit->BatchUpdateInstancesTransforms(0, NearField, true, true, true);

    // Project velocity onto the image plane of each mote. Forward motion
    // produces short radial streaks and a tour jump resets them immediately.
    NearField.Reset();
    for (int32 I = ChipCount; I < Seeds.Num(); ++I)
    {
        const FTransform& Seed = Seeds[I];
        const FVector D = Relative(Seed.GetLocation(), Eye, 14000.);
        const double Range = D.Size();
        const double Amount = Seed.GetScale3D().X * FMath::SmoothStep(160.,630.,Range) *
            (1.-FMath::SmoothStep(4480.,7000.,Range));
        const FVector Axis = D.GetSafeNormal(UE_SMALL_NUMBER, Forward);
        const FVector Streak = FVector::VectorPlaneProject(DriftSpeed, Axis);
        const double Width = Amount * FMath::Max(.034, Range * .000026) / (1. + Speed * .00011);
        const double Length = Amount * (.072 + Streak.Size() * .00036);
        const FQuat Facing = FRotationMatrix::MakeFromZX(Axis, Streak.GetSafeNormal(UE_SMALL_NUMBER, FVector::UpVector)).ToQuat();
        NearField.Emplace(Facing, Eye + D, FVector(FMath::Max(.0001,Length), FMath::Max(.0001,Width), 1.));
    }
    Dust->BatchUpdateInstancesTransforms(0, NearField, true, true, true);
}
