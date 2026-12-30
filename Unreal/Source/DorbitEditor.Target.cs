using UnrealBuildTool;

public class DorbitEditorTarget : TargetRules
{
    public DorbitEditorTarget(TargetInfo Target) : base(Target)
    {
        Type = TargetType.Editor;
        DefaultBuildSettings = BuildSettingsVersion.Latest;
        IncludeOrderVersion = EngineIncludeOrderVersion.Latest;
        ExtraModuleNames.AddRange(new[] { "Dorbit", "DorbitEditor" });
    }
}
