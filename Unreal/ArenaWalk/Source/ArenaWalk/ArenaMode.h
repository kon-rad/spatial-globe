#pragma once
#include "CoreMinimal.h"
#include "GameFramework/GameModeBase.h"
#include "GameFramework/Character.h"
#include "GameFramework/HUD.h"
#include "ArenaMode.generated.h"

UCLASS()
class AArenaWalker : public ACharacter
{
    GENERATED_BODY()
public:
    AArenaWalker();
    virtual void Tick(float DeltaSeconds) override;
};

UCLASS()
class AArenaHUD : public AHUD
{
    GENERATED_BODY()
public:
    virtual void DrawHUD() override;
};

UCLASS()
class AArenaMode : public AGameModeBase
{
    GENERATED_BODY()
public:
    AArenaMode();
    virtual void StartPlay() override;
};
