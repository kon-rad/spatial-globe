#include "ArenaMode.h"
#include "Camera/CameraComponent.h"
#include "Components/InstancedStaticMeshComponent.h"
#include "Components/DirectionalLightComponent.h"
#include "Engine/DirectionalLight.h"
#include "Engine/StaticMesh.h"
#include "GameFramework/CharacterMovementComponent.h"
#include "GameFramework/PlayerController.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Misc/FileHelper.h"
#include "Serialization/JsonSerializer.h"

IMPLEMENT_PRIMARY_GAME_MODULE(FDefaultGameModuleImpl, ArenaWalk, "ArenaWalk");

AArenaWalker::AArenaWalker()
{
    PrimaryActorTick.bCanEverTick = true;
    auto* Camera = CreateDefaultSubobject<UCameraComponent>(TEXT("Eyes"));
    Camera->SetupAttachment(GetRootComponent());
    Camera->SetRelativeLocation(FVector(0,0,76));
    Camera->bUsePawnControlRotation = true;
    GetCharacterMovement()->MaxWalkSpeed = 150;
    GetCharacterMovement()->MaxStepHeight = 15;
}

void AArenaWalker::Tick(float DeltaSeconds)
{
    Super::Tick(DeltaSeconds);
    auto* PC = Cast<APlayerController>(Controller);
    if (!PC || !PC->IsLocalController()) return;
    const auto Axis = [PC](FKey A, FKey B) {
        return float(PC->IsInputKeyDown(A)) - float(PC->IsInputKeyDown(B));
    };
    AddControllerYawInput(Axis(EKeys::Right,EKeys::Left) * DeltaSeconds * 60);
    AddMovementInput(GetActorForwardVector(),Axis(EKeys::W,EKeys::S));
    AddMovementInput(GetActorRightVector(),Axis(EKeys::D,EKeys::A));
}

void AArenaHUD::DrawHUD()
{
    Super::DrawHUD();
    DrawText(TEXT("OpenStreetMap contributors | ODbL | openstreetmap.org/copyright"),
             FLinearColor::White,24,24);
}

AArenaMode::AArenaMode()
{
    DefaultPawnClass = AArenaWalker::StaticClass();
    HUDClass = AArenaHUD::StaticClass();
}

void AArenaMode::StartPlay()
{
    Super::StartPlay();
    auto* PC = GetWorld()->GetFirstPlayerController();
    auto* Walker = PC ? Cast<AArenaWalker>(PC->GetPawn()) : nullptr;
    if (!Walker) return;
    Walker->GetCharacterMovement()->DisableMovement();
    const FString Path = FPaths::ProjectContentDir() / TEXT("Districts/District.json");
    FString Body;
    TSharedPtr<FJsonObject> Root;
    const TArray<TSharedPtr<FJsonValue>>* Rows = nullptr;
    double Version = 0;
    if (!FFileHelper::LoadFileToString(Body,*Path) || Body.Len() > 1000000 ||
        !FJsonSerializer::Deserialize(TJsonReaderFactory<>::Create(Body),Root) || !Root ||
        !Root->TryGetNumberField(TEXT("version"),Version) || Version != 1 ||
        !Root->TryGetArrayField(TEXT("strips"),Rows) || Rows->IsEmpty() || Rows->Num()>1400)
    {
        UE_LOG(LogTemp, Error, TEXT("Missing or invalid district at %s"),*Path);
        return;
    }

    auto* Cube = LoadObject<UStaticMesh>(nullptr,TEXT("/Engine/BasicShapes/Cube.Cube"));
    if (!Cube) return;
    auto* District = GetWorld()->SpawnActor<AActor>();
    auto* Anchor = NewObject<USceneComponent>(District);
    District->SetRootComponent(Anchor);
    Anchor->RegisterComponent();
    const auto MakeLayer = [District,Anchor,Cube](FLinearColor Color, bool Solid) {
        auto* Layer = NewObject<UInstancedStaticMeshComponent>(District);
        Layer->SetupAttachment(Anchor);
        Layer->SetStaticMesh(Cube);
        Layer->SetCollisionProfileName(Solid ? TEXT("BlockAll") : TEXT("NoCollision"));
        Layer->RegisterComponent();
        if (auto* Mat = Layer->CreateDynamicMaterialInstance(0))
            Mat->SetVectorParameterValue(TEXT("Color"),Color);
        return Layer;
    };
    auto* Floor = MakeLayer(FLinearColor(0.12,0.16,0.19),true);
    auto* Walls = MakeLayer(FLinearColor(0.22,0.43,0.62),true);
    auto* Streets = MakeLayer(FLinearColor(0.12,0.78,0.67),false);
    Floor->AddInstance(FTransform(FQuat::Identity,FVector(0,0,-50),FVector(660,660,1)));
    TArray<FVector> Starts;
    for (const auto& Value : *Rows)
    {
        const TSharedPtr<FJsonObject>* Row = nullptr;
        if (!Value->TryGetObject(Row) || !Row || !Row->IsValid()) continue;
        const auto& S = **Row;
        double E,N,L,W,H,A;
        bool Wall;
        if (!S.TryGetNumberField(TEXT("east"),E) || !S.TryGetNumberField(TEXT("north"),N) ||
            !S.TryGetNumberField(TEXT("length"),L) || !S.TryGetNumberField(TEXT("width"),W) ||
            !S.TryGetNumberField(TEXT("height"),H) || !S.TryGetNumberField(TEXT("angle"),A) ||
            !S.TryGetBoolField(TEXT("wall"),Wall) || FMath::Abs(E)>320 || FMath::Abs(N)>320 ||
            L<=0 || L>640 || W<=0 || W>10 || H<=0 || H>200 || FMath::Abs(A)>3.15) continue;
        // Engine cube has a one metre side. UE yaw is clockwise from north.
        const FRotator Rotation(0,90-FMath::RadiansToDegrees(A),0);
        (Wall ? Walls : Streets)->AddInstance(FTransform(Rotation,FVector(N*100,E*100,H*50),FVector(L,W,H)));
        if (!Wall) Starts.Add(FVector(N*100,E*100,100));
    }
    auto* Sun = GetWorld()->SpawnActor<ADirectionalLight>();
    Sun->GetLightComponent()->SetMobility(EComponentMobility::Movable);
    Sun->SetActorRotation(FRotator(-55,35,0));
    for (const auto& Point : Starts)
    {
        if (Walker->TeleportTo(Point,FRotator::Zero))
        {
            Walker->GetCharacterMovement()->SetMovementMode(MOVE_Walking);
            return;
        }
    }
    UE_LOG(LogTemp,Error,TEXT("No free street spawn"));
}
