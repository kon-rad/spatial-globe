using UnrealBuildTool;

public class ArenaWalkEditorTarget : TargetRules
{
    public ArenaWalkEditorTarget(TargetInfo Target) : base(Target)
    {
        Type = TargetType.Editor;
        DefaultBuildSettings = BuildSettingsVersion.Latest;
        ExtraModuleNames.Add("ArenaWalk");
    }
}
