using UnrealBuildTool;

public class DorbitEditor : ModuleRules
{
    public DorbitEditor(ReadOnlyTargetRules Target) : base(Target)
    {
        PCHUsage = PCHUsageMode.UseExplicitOrSharedPCHs;
        PublicDependencyModuleNames.AddRange(new[] { "Core", "CoreUObject", "Engine" });
        PrivateDependencyModuleNames.AddRange(new[] { "AssetRegistry", "MeshDescription", "StaticMeshDescription", "PhysicsCore" });
    }
}
