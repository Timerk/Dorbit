#include "DorbitMeshDecoder.h"

#if WITH_DEV_AUTOMATION_TESTS

#include "MeshDescription.h"
#include "Misc/AutomationTest.h"
#include "Serialization/MemoryWriter.h"
#include "StaticMeshAttributes.h"

IMPLEMENT_SIMPLE_AUTOMATION_TEST(FDorbitMeshDecodeTest, "Dorbit.Trial.MeshDecode",
    EAutomationTestFlags::EditorContext | EAutomationTestFlags::ProductFilter)

bool FDorbitMeshDecodeTest::RunTest(const FString& Parameters)
{
    TArray<uint8> Bytes;
    FMemoryWriter Writer(Bytes);
    uint32 Header[] = {0x44524232, 1, 3, 3};
    float Vertices[][14] = {
        {0, 0, -1, 0, 0, 1, 8.25f, 0.3f, 0.25f, 0.5f, 1, 0.75f, 0.03f, 0.09f},
        {0, 1, -1, 0, 0, 1, 8.25f, 0.3f, 0.25f, 0.5f, 1, 0.75f, 0.03f, 0.09f},
        {1, 0, -1, 0, 0, 1, 8.25f, 0.3f, 0.25f, 0.5f, 1, 0.75f, 0.03f, 0.09f}
    };
    uint32 Indices[] = {0, 1, 2};
    Writer.Serialize(Header, sizeof(Header));
    Writer.Serialize(Vertices, sizeof(Vertices));
    Writer.Serialize(Indices, sizeof(Indices));

    FMeshDescription Mesh;
    bool bConstantUV = false;
    const FString Error = DorbitMesh::Decode(Bytes, 1, Mesh, bConstantUV);
    if (!Error.IsEmpty())
    {
        AddError(Error);
        return false;
    }

    FStaticMeshAttributes Attributes(Mesh);
    const auto Corners = Mesh.GetTriangleVertexInstances(FTriangleID(0));
    const auto Positions = Attributes.GetVertexPositions();
    const FVector3f A = Positions[Mesh.GetVertexInstanceVertex(Corners[0])];
    const FVector3f B = Positions[Mesh.GetVertexInstanceVertex(Corners[1])];
    const FVector3f C = Positions[Mesh.GetVertexInstanceVertex(Corners[2])];
    const FVector3f Normal = Attributes.GetVertexInstanceNormals()[Corners[0]];
    TestTrue(TEXT("Godot metres to UE centimetres"), A == FVector3f(100, 0, 0) &&
        B == FVector3f(100, 100, 0) && C == FVector3f(100, 0, 100));
    TestTrue(TEXT("Front face agrees with the imported normal"),
        Normal.Equals(FVector3f(-1, 0, 0)) && FVector3f::CrossProduct(C - A, B - A).GetSafeNormal().Equals(Normal));
    TestTrue(TEXT("Material tag survives"), bConstantUV &&
        Attributes.GetVertexInstanceUVs().Get(Corners[0], 0) == FVector2f(8.25f, 0.3f));
    TestTrue(TEXT("Warm and cool spill survive in UV1"),
        Attributes.GetVertexInstanceUVs().Get(Corners[0], 1) == FVector2f(0.03f, 0.09f));
    const FVector3f Tangent = Attributes.GetVertexInstanceTangents()[Corners[0]];
    TestEqual(TEXT("Unit tangent"), Tangent.SizeSquared(), 1.0f);
    TestEqual(TEXT("Orthogonal tangent"), FVector3f::DotProduct(Normal, Tangent), 0.0f);
    const FLinearColor Color(Attributes.GetVertexInstanceColors()[Corners[0]]);
    TestTrue(TEXT("Linear shader RGB and lamp alpha"), Color.ToFColor(true) == FColor(64, 128, 255, 191));

    const auto Rejected = [&Bytes](int32 Materials)
    {
        FMeshDescription Scratch;
        bool bConstant = false;
        return !DorbitMesh::Decode(Bytes, Materials, Scratch, bConstant).IsEmpty();
    };
    TestTrue(TEXT("Mismatched material count"), Rejected(2));
    Bytes.Add(0);
    TestTrue(TEXT("Trailing data"), Rejected(1));
    Bytes.Pop();
    Bytes[Bytes.Num() - 4] = 3;
    TestTrue(TEXT("Out-of-range index"), Rejected(1));
    Bytes.Pop();
    TestTrue(TEXT("Truncated section"), Rejected(1));
    return true;
}

#endif
