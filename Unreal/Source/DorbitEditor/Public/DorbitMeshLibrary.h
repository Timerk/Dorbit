#pragma once

#include "CoreMinimal.h"
#include "Kismet/BlueprintFunctionLibrary.h"
#include "DorbitMeshLibrary.generated.h"

class UMaterialInterface;
class UStaticMesh;

UCLASS()
class DORBITEDITOR_API UDorbitMeshLibrary : public UBlueprintFunctionLibrary
{
    GENERATED_BODY()

public:
    /** Import a DRB2 file with one material per section. Returns null on import or save failure. */
    UFUNCTION(BlueprintCallable, Category = "Dorbit")
    static UStaticMesh* ImportTrialMesh(const FString& FilePath, const FString& AssetName,
        const TArray<UMaterialInterface*>& Materials, bool bNanite);
};
