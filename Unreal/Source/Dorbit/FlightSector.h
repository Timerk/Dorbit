#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "GameFramework/GameModeBase.h"
#include "FlightSector.generated.h"

class UMaterialInstanceDynamic;
class UNiagaraSystem;
class UPointLightComponent;
class UStaticMeshComponent;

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

private:
    UStaticMeshComponent* Model(const TCHAR* Name, const FVector& Position, double Scale);
    UStaticMeshComponent* Glow(const TCHAR* Shape, const FLinearColor& Color, const TCHAR* MaterialName = TEXT("M_Pulse"));
    UPointLightComponent* Lamp(const FVector& Position, const FLinearColor& Color, float Radius, float Power);
    void BuildStation();
    void BuildField();
    void BuildSky();
    void RunSmokeTest();

    UPROPERTY()
    TObjectPtr<UStaticMeshComponent> Enemy;
    UPROPERTY()
    TObjectPtr<UStaticMeshComponent> Sky;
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
