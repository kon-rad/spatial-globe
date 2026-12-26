using UnrealBuildTool;

public class ArenaWalk : ModuleRules
{
    public ArenaWalk(ReadOnlyTargetRules Target) : base(Target)
    {
        PCHUsage = PCHUsageMode.UseExplicitOrSharedPCHs;
        PublicDependencyModuleNames.AddRange(new[] {"Core", "CoreUObject", "Engine", "InputCore", "Json"});
    }
}
