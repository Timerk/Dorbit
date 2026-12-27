#include "DorbitMeshLibrary.h"

#include "AssetRegistry/AssetRegistryModule.h"
#include "DorbitMeshDecoder.h"
#include "Engine/StaticMesh.h"
#include "Materials/MaterialInterface.h"
#include "MeshDescription.h"
#include "Misc/FileHelper.h"
#include "Misc/PackageName.h"
#include "PhysicsEngine/BodySetup.h"
#include "StaticMeshCompiler.h"
#include "UObject/Package.h"
#include "UObject/SavePackage.h"

DEFINE_LOG_CATEGORY_STATIC(LogDorbitMesh, Log, All);

UStaticMesh* UDorbitMeshLibrary::ImportTrialMesh(const FString& FilePath, const FString& AssetName,
    const TArray<UMaterialInterface*>& Materials, bool bNanite)
{
    const FString PackageName = TEXT("/Game/Trial/") + AssetName;
    if (AssetName.IsEmpty() || AssetName.Contains(TEXT("/")) || PackageName.Len() >= NAME_SIZE ||
        !FPackageName::IsValidLongPackageName(PackageName) || FName(*AssetName).IsNone() ||
        !FPackageName::IsValidObjectPath(PackageName + TEXT(".") + AssetName))
    {
        UE_LOG(LogDorbitMesh, Error, TEXT("Invalid trial mesh name '%s'"), *AssetName);
        return nullptr;
    }
    for (UMaterialInterface* Material : Materials)
    {
        if (!IsValid(Material))
        {
            UE_LOG(LogDorbitMesh, Error, TEXT("%s has a missing material"), *AssetName);
            return nullptr;
        }
    }

    FMeshDescription Description;
    bool bConstantUV = false;
    {
        TArray<uint8> Bytes;
        if (!FFileHelper::LoadFileToArray(Bytes, *FilePath))
        {
            UE_LOG(LogDorbitMesh, Error, TEXT("Cannot read %s"), *FilePath);
            return nullptr;
        }
        const FString Error = DorbitMesh::Decode(Bytes, Materials.Num(), Description, bConstantUV);
        if (!Error.IsEmpty())
        {
            UE_LOG(LogDorbitMesh, Error, TEXT("%s: %s"), *FilePath, *Error);
            return nullptr;
        }
    }

    const bool bOnDisk = FPackageName::DoesPackageExist(PackageName);
    UPackage* Package = bOnDisk ? LoadPackage(nullptr, *PackageName, LOAD_None) : CreatePackage(*PackageName);
    if (!Package)
    {
        UE_LOG(LogDorbitMesh, Error, TEXT("Cannot open %s"), *PackageName);
        return nullptr;
    }
    Package->FullyLoad();
    const FName Name(*AssetName);
    UObject* Existing = FindObjectFast<UObject>(Package, Name);
    UStaticMesh* Mesh = Cast<UStaticMesh>(Existing);
    if ((Existing || bOnDisk) && !Mesh)
    {
        UE_LOG(LogDorbitMesh, Error, TEXT("Refusing to overwrite a different asset at %s"), *PackageName);
        return nullptr;
    }

    if (Mesh)
    {
        Mesh->PreEditChange(nullptr);
    }
    else
    {
        Mesh = NewObject<UStaticMesh>(Package, Name, RF_Public | RF_Standalone | RF_Transactional);
    }
    Mesh->SetNumSourceModels(1);
    // Each stationary rock instance shares the collision triangles of its source mesh.
    const bool bRock = AssetName.StartsWith(TEXT("Rock"));
    TArray<FStaticMaterial> Slots;
    Slots.Reserve(Materials.Num());
    Mesh->GetSectionInfoMap().Clear();
    Mesh->GetOriginalSectionInfoMap().Clear();
    for (int32 Section = 0; Section < Materials.Num(); ++Section)
    {
        const FName Slot = DorbitMesh::SlotName(Section);
        Slots.Emplace(Materials[Section], Slot, Slot);
        FMeshSectionInfo Info(Section);
        Info.bEnableCollision = bRock;
        Mesh->GetSectionInfoMap().Set(0, Section, Info);
        Mesh->GetOriginalSectionInfoMap().Set(0, Section, Info);
    }
    Mesh->SetStaticMaterials(Slots);
    if (bRock)
    {
        Mesh->CreateBodySetup();
        Mesh->GetBodySetup()->CollisionTraceFlag = CTF_UseComplexAsSimple;
        Mesh->GetBodySetup()->InvalidatePhysicsData();
    }

    FMeshBuildSettings& Settings = Mesh->GetSourceModel(0).BuildSettings;
    Settings.bRecomputeNormals = false;
    Settings.bRecomputeTangents = !bConstantUV;
    Settings.bUseMikkTSpace = !bConstantUV;
    Settings.bUseFullPrecisionUVs = true;
    Settings.bGenerateLightmapUVs = false;
    Mesh->SetLightMapCoordinateIndex(0);
    Mesh->MarkAsNotHavingNavigationData();
    FMeshNaniteSettings Nanite;
    Nanite.bEnabled = bNanite;
    Nanite.bExplicitTangents = bNanite;
    Nanite.bLerpUVs = !bConstantUV;
    Mesh->SetNaniteSettings(Nanite);

    Mesh->CreateMeshDescription(0, MoveTemp(Description));
    UStaticMesh::FCommitMeshDescriptionParams Commit;
    Commit.bUseHashAsGuid = true;
    Mesh->CommitMeshDescription(0, Commit);
    // PostEditChange builds the mesh. Finish its asynchronous build before saving.
    Mesh->PostEditChange();
    FStaticMeshCompilingManager::Get().FinishCompilation({Mesh});
    if (!Mesh->HasValidRenderData() || Mesh->GetNumTriangles(0) == 0 ||
        Mesh->GetNumSections(0) != Materials.Num() || (bNanite && !Mesh->HasValidNaniteData()))
    {
        UE_LOG(LogDorbitMesh, Error, TEXT("Static mesh build failed for %s (Nanite=%d)"), *PackageName, int32(bNanite));
        return nullptr;
    }
    if (!Existing)
    {
        FAssetRegistryModule::AssetCreated(Mesh);
    }
    const FString Filename = FPackageName::LongPackageNameToFilename(PackageName, FPackageName::GetAssetPackageExtension());
    FSavePackageArgs SaveArgs;
    SaveArgs.TopLevelFlags = RF_Public | RF_Standalone;
    SaveArgs.SaveFlags = SAVE_NoError;
    if (!UPackage::SavePackage(Package, Mesh, *Filename, SaveArgs))
    {
        UE_LOG(LogDorbitMesh, Error, TEXT("Cannot save %s"), *Filename);
        return nullptr;
    }
    return Mesh;
}
