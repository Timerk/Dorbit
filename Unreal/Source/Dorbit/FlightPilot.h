#pragma once

#include "CoreMinimal.h"
#include "GameFramework/HUD.h"
#include "GameFramework/Pawn.h"
#include "FlightPilot.generated.h"

class AFlightSector;
class FFlightLink;
class UFont;
class UStaticMeshComponent;

struct FWaymarkDrive
{
    FVector Velocity = FVector::ZeroVector; // World space, cm/s
    float Energy = 100.f;
    bool bBoost = false;
    bool bRecharging = false;

    void Step(float Seconds, const FVector& Thrust, bool bShift);
};

enum class EFlightLaser { Idle, Ready, Firing, Range, Arc, Blocked, TooClose };
enum class EFlightImpact { Shield, ShieldBreak, Hull, Destruction };

struct FSentinelCombat
{
    static constexpr float MaxShield = 2000.f;
    static constexpr float MaxHull = 4000.f;
    float Shield = MaxShield;
    float Hull = MaxHull;
    float Respawn = 0.f;
    float Reload = 0.f;
    float SinceHit = 0.f;
    int32 Kills = 0;
    bool bSelected = false;
    bool bAuto = false;
    bool bShieldHit = false;
    EFlightLaser Laser = EFlightLaser::Idle;

    // Returns true only on the frame a volley hits.
    bool Step(float Seconds, const FVector& Offset, const FVector& Forward, bool bClear);
    EFlightImpact Impact() const
    {
        if (Hull <= 0.f) return EFlightImpact::Destruction;
        if (!bShieldHit) return EFlightImpact::Hull;
        return Shield > 0.f ? EFlightImpact::Shield : EFlightImpact::ShieldBreak;
    }
};

UCLASS()
class DORBIT_API AFlightPilot : public APawn
{
    GENERATED_BODY()

public:
    AFlightPilot();
    virtual void BeginPlay() override;
    virtual void EndPlay(const EEndPlayReason::Type Reason) override;
    virtual void Tick(float DeltaSeconds) override;
    virtual void CalcCamera(float DeltaTime, FMinimalViewInfo& OutResult) override;
    virtual FVector GetVelocity() const override { return Drive.Velocity; }

    void ResetFlight();
    void TourPose(const FVector& Location, const FRotator& Facing);
    void SelectTarget();
    void ToggleFire();
    float SpeedMetres() const { return Drive.Velocity.Size() / 100.0; }
    int32 KillCount() const { return Combat.Kills; }
    bool IsInspecting() const { return bInspect; }
    bool IsHUDHidden() const { return bHideHUD; }
    bool HasTarget() const { return Combat.bSelected && Combat.Respawn == 0.f; }
    bool HasWaypoint() const { return Waypoint != INDEX_NONE; }

private:
    friend class AFlightHUD;
    TSharedPtr<FFlightLink> Link;

    UPROPERTY()
    TObjectPtr<UStaticMeshComponent> HullMesh;
    TWeakObjectPtr<AFlightSector> Sector;
    TWeakObjectPtr<APlayerController> MouseOwner;
    FWaymarkDrive Drive;
    FSentinelCombat Combat;
    FVector2D PendingLook = FVector2D::ZeroVector;
    FVector2D Cursor = FVector2D::ZeroVector;
    float VerticalFov = 65.f;
    int32 Waypoint = INDEX_NONE;
    bool bSteering = false;
    bool bHideHUD = false;
    bool bInspect = false;
    bool bTrackPulse = false;
    float OrbitYaw = 0.f;

    float Lens() const { return bInspect ? 37.f : VerticalFov; }
    void FindSector();
    void PollInput(APlayerController& PC, float Seconds);
    void MoveHull(float Seconds);
    void UpdateCombat(float Seconds);
    bool ClearSight(const FVector& Start, const FVector& End) const;
    bool ProjectContact(APlayerController& PC, FVector2D& Screen, float& Radius) const;
};

UCLASS()
class DORBIT_API AFlightHUD : public AHUD
{
    GENERATED_BODY()

public:
    virtual void BeginPlay() override;
    virtual void DrawHUD() override;

private:
    UPROPERTY(Transient)
    TObjectPtr<UFont> LabelFont;
    UPROPERTY(Transient)
    TObjectPtr<UFont> KeyFont;
    UPROPERTY(Transient)
    TObjectPtr<UFont> SpeedFont;
};
