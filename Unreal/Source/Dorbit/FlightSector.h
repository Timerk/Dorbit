#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "GameFramework/GameModeBase.h"
#include "FlightSector.generated.h"

class UMaterialInstanceDynamic;
class UNiagaraSystem;
class UPointLightComponent;
class UStaticMeshComponent;
class AFlightPilot;
class USphereComponent;
class UInstancedStaticMeshComponent;

UCLASS()
class DORBIT_API AFlightMode : public AGameModeBase
{
    GENERATED_BODY()

public:
    AFlightMode();
    virtual void StartPlay() override;
};

UCLASS()
class DORBIT_API AFlightSector : public AActor
{
    GENERATED_BODY()

public:
    AFlightSector();
    virtual void BeginPlay() override;
    virtual void Tick(float DeltaSeconds) override;
    FVector TargetPosition() const;
    void SetTargetVisible(bool bVisible);
    void FireLaser(const FVector& Start, const FVector& End, bool bShield, bool bKilled);
    void TrackLaser(const FVector& Start);
    void SetDrive(const FTransform& HullTransform, float Power, bool bBoost);
    static FVector MapPoint(const FVector& GodotMetres);
    void Visit(AFlightPilot* Pilot, int32 Stop);

private:
    UStaticMeshComponent* Model(const TCHAR* Name, const FVector& Position, double Scale);
    UStaticMeshComponent* Glow(const TCHAR* Shape, const FLinearColor& Color, const TCHAR* MaterialName = TEXT("M_Pulse"));
    UPointLightComponent* Lamp(const FVector& Position, const FLinearColor& Color, float Radius, float Power);
    void Beacon(const FVector& Position, const FLinearColor& Color, float Diameter);
    void BuildStation();
    void BuildField();
    void UpdateField();
    void CheckField();
    void BuildDust();
    void Drift(const FVector& Eye, const FRotator& View, float Seconds);
    void BuildSky();
    void RunSmokeTest();

    // Components are owned by this actor for the life of the map.
    struct FFreightRun
    {
        UStaticMeshComponent* Sled;
        FVector Start;
        double EndX;
        double Duration;
        double Offset;
        double Phase;
    };
    TArray<FFreightRun> Runs;
    TArray<TPair<UStaticMeshComponent*, double>> Rings;
    TArray<TPair<UStaticMeshComponent*, FTransform>> Patrol;
    TArray<USphereComponent*> Rocks;
    TArray<UStaticMeshComponent*> Spinning;
    UPROPERTY()
    TArray<TObjectPtr<UMaterialInstanceDynamic>> Passage;
    FVector GateCenter = FVector::ZeroVector;
    FVector LastStop = FVector::ZeroVector;
    int32 TourStop = 0;
    UPROPERTY()
    TObjectPtr<UInstancedStaticMeshComponent> Grit;
    UPROPERTY()
    TObjectPtr<UInstancedStaticMeshComponent> Dust;
    TArray<FTransform> Seeds;
    TArray<FTransform> NearField;
    FVector PreviousEye = FVector::ZeroVector;
    bool bHasEye = false;
    FVector DriftSpeed = FVector::ZeroVector;

    UPROPERTY()
    TObjectPtr<UStaticMeshComponent> Enemy;
    UPROPERTY()
    TObjectPtr<UStaticMeshComponent> Sky;
    UPROPERTY()
    TObjectPtr<UStaticMeshComponent> Colony;
    UPROPERTY()
    TObjectPtr<UMaterialInstanceDynamic> SkySurface;
    UPROPERTY()
    TObjectPtr<UStaticMeshComponent> Shield;
    UPROPERTY()
    TObjectPtr<UStaticMeshComponent> Beam;
    UPROPERTY()
    TObjectPtr<UStaticMeshComponent> Detonation;
    UPROPERTY()
    TObjectPtr<UPointLightComponent> Flash;
    UPROPERTY()
    TObjectPtr<UPointLightComponent> ExhaustLight;
    UPROPERTY()
    TArray<TObjectPtr<UStaticMeshComponent>> Jets;
    UPROPERTY()
    TObjectPtr<UNiagaraSystem> Blast;
    UPROPERTY()
    TObjectPtr<UNiagaraSystem> Sparks;

    float TimeInFlight = 0.f;
    float PulseAge = 1.f;
    bool bShieldStrike = false;
    bool bDetonating = false;
    float FlashPower = 0.f;
    float Throttle = 0.f;
    int32 SmokeStep = 0;
    bool bTest = false;
    bool bAssetsReady = true;
};
