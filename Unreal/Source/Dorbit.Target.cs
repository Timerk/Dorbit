using UnrealBuildTool;

public class DorbitTarget : TargetRules
{
    public DorbitTarget(TargetInfo Target) : base(Target)
    {
        Type = TargetType.Game;
        DefaultBuildSettings = BuildSettingsVersion.Latest;
        IncludeOrderVersion = EngineIncludeOrderVersion.Latest;
        ExtraModuleNames.Add("Dorbit");
    }
}
