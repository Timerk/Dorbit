#pragma once

#include "CoreMinimal.h"

struct FMeshDescription;

namespace DorbitMesh
{
FName SlotName(int32 Section);

/** Returns an empty string on success. Discard the partial description on error. */
FString Decode(const TArray<uint8>& Bytes, int32 MaterialCount, FMeshDescription& Description, bool& bConstantUV);
}
