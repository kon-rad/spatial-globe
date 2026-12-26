using UnrealBuildTool;

public class ArenaWalkTarget : TargetRules
{
    public ArenaWalkTarget(TargetInfo Target) : base(Target)
    {
        Type = TargetType.Game;
        DefaultBuildSettings = BuildSettingsVersion.Latest;
        ExtraModuleNames.Add("ArenaWalk");
    }
}
