#include "DorbitMeshDecoder.h"

#include "MeshDescription.h"
#include "Serialization/MemoryReader.h"
#include "StaticMeshAttributes.h"

namespace DorbitMesh
{
struct FVertex
{
    FVertexID Id;
    FVector3f Position;
    FVector3f Normal;
    FVector2f UV;
    FVector2f Light;
    FVector4f Color;
};

FName SlotName(int32 Section)
{
    return FName(*FString::Printf(TEXT("Section_%d"), Section));
}

// Read the entire description before touching the destination package.
FString Decode(const TArray<uint8>& Bytes, int32 MaterialCount, FMeshDescription& Description, bool& bConstantUV)
{
    static_assert(PLATFORM_LITTLE_ENDIAN, "DRB2 stores little-endian floats and indices");
    FMemoryReader Reader(Bytes);
    uint32 Magic = 0, SectionCount = 0;
    Reader << Magic << SectionCount;
    if (Reader.IsError() || Magic != 0x44524232 || !SectionCount || SectionCount > MAX_uint16 ||
        SectionCount != uint32(MaterialCount))
    {
        return TEXT("Expected DRB2 with one material per section");
    }

    FStaticMeshAttributes Attributes(Description);
    Attributes.Register();
    auto Positions = Attributes.GetVertexPositions();
    auto Normals = Attributes.GetVertexInstanceNormals();
    auto UVs = Attributes.GetVertexInstanceUVs();
    auto Colors = Attributes.GetVertexInstanceColors();
    auto Slots = Attributes.GetPolygonGroupMaterialSlotNames();
    UVs.SetNumChannels(2);
    bConstantUV = true;
    Description.SuspendPolygonGroupIndexing();

    for (int32 Section = 0; Section < MaterialCount; ++Section)
    {
        uint32 VertexCount = 0, IndexCount = 0;
        Reader << VertexCount << IndexCount;
        const int64 PayloadSize = int64(VertexCount) * 14 * sizeof(float) + int64(IndexCount) * sizeof(uint32);
        if (Reader.IsError() || VertexCount < 3 || !IndexCount || IndexCount % 3 ||
            PayloadSize > Reader.TotalSize() - Reader.Tell())
        {
            return FString::Printf(TEXT("Invalid or truncated section %d"), Section);
        }

        const FPolygonGroupID Group = Description.CreatePolygonGroup();
        Slots[Group] = SlotName(Section);
        Description.ReserveNewVertices(VertexCount);
        Description.ReserveNewVertexInstances(IndexCount);
        Description.ReserveNewTriangles(IndexCount / 3);
        Description.ReserveNewPolygons(IndexCount / 3);
        TArray<FVertex> Vertices;
        Vertices.SetNum(VertexCount);
        for (FVertex& Vertex : Vertices)
        {
            float V[14];
            Reader.Serialize(V, sizeof(V));
            for (float Component : V)
            {
                if (!FMath::IsFinite(Component))
                {
                    return FString::Printf(TEXT("Non-finite vertex in section %d"), Section);
                }
            }
            Vertex.Position = FVector3f(-V[2], V[0], V[1]) * 100.0f;
            Vertex.Normal = FVector3f(-V[5], V[3], V[4]);
            if (Vertex.Position.ContainsNaN() || !Vertex.Normal.Normalize() || Vertex.Normal.IsNearlyZero())
            {
                return FString::Printf(TEXT("Invalid position or normal in section %d"), Section);
            }
            Vertex.UV = FVector2f(V[6], V[7]);
            Vertex.Light = FVector2f(V[12], V[13]);
            // StaticMeshBuilder packs RGB as sRGB, but the VertexColor shader input
            // reads the bytes directly. Preserve the encoded paint and lamp bytes.
            const FLinearColor Color(V[8], V[9], V[10], V[11]);
            Vertex.Color = FVector4f(FLinearColor::FromSRGBColor(Color.ToFColor(false)));
            Vertex.Id = Description.CreateVertex();
            Positions[Vertex.Id] = Vertex.Position;
        }

        const int32 InitialTriangles = Description.Triangles().Num();
        for (uint32 Index = 0; Index < IndexCount; Index += 3)
        {
            uint32 Triangle[3];
            Reader.Serialize(Triangle, sizeof(Triangle));
            if (Triangle[0] >= VertexCount || Triangle[1] >= VertexCount || Triangle[2] >= VertexCount)
            {
                return FString::Printf(TEXT("Invalid index in section %d, triangle %u"), Section, Index / 3);
            }
            const FVertex& A = Vertices[Triangle[0]];
            const FVertex& B = Vertices[Triangle[1]];
            const FVertex& C = Vertices[Triangle[2]];
            // UE computes (C-A) x (B-A). The axis conversion reflects the mesh,
            // so reverse clockwise Godot triangles unless normals say otherwise.
            const FVector3f Face = FVector3f::CrossProduct(C.Position - A.Position, B.Position - A.Position);
            if (Face.ContainsNaN())
            {
                return FString::Printf(TEXT("Invalid triangle in section %d"), Section);
            }
            if (Face.IsZero())
            {
                continue;
            }
            if (FVector3f::DotProduct(Face, A.Normal + B.Normal + C.Normal) <= 0.0f)
            {
                Swap(Triangle[1], Triangle[2]);
            }
            bConstantUV = bConstantUV && A.UV == B.UV && A.UV == C.UV;

            FVertexInstanceID Corners[3];
            for (int32 Corner = 0; Corner < 3; ++Corner)
            {
                const FVertex& Vertex = Vertices[Triangle[Corner]];
                const FVertexInstanceID Instance = Description.CreateVertexInstance(Vertex.Id);
                Corners[Corner] = Instance;
                Normals[Instance] = Vertex.Normal;
                UVs.Set(Instance, 0, Vertex.UV);
                UVs.Set(Instance, 1, Vertex.Light);
                Colors[Instance] = Vertex.Color;
            }
            Description.CreateTriangle(Group, Corners);
        }
        if (Description.Triangles().Num() == InitialTriangles)
        {
            return FString::Printf(TEXT("No usable triangles in section %d"), Section);
        }
    }
    Description.ResumePolygonGroupIndexing();
    if (Reader.IsError() || Reader.Tell() != Reader.TotalSize())
    {
        return TEXT("Unexpected end or trailing data");
    }

    // Outpost UV0 carries per-face material parameters. There is no UV gradient
    // for MikkTSpace, so supply a stable orthonormal frame on this mesh.
    if (bConstantUV)
    {
        auto Tangents = Attributes.GetVertexInstanceTangents();
        auto Signs = Attributes.GetVertexInstanceBinormalSigns();
        for (FVertexInstanceID Instance : Description.VertexInstances().GetElementIDs())
        {
            FVector3f Tangent, Bitangent;
            Normals[Instance].FindBestAxisVectors(Tangent, Bitangent);
            Tangents[Instance] = Tangent;
            Signs[Instance] = 1.0f;
        }
    }
    return {};
}
}
