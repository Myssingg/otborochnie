using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// Складской справочник материалов и запчастей; остаток уменьшается триггером списания по заявке
/// </summary>
public partial class Material
{
    public Guid Id { get; set; }

    /// <summary>
    /// Код материала (например, М-001 — кириллическая «М»)
    /// </summary>
    public string Code { get; set; } = null!;

    public string Name { get; set; } = null!;

    public string Unit { get; set; } = null!;

    public decimal StockQuantity { get; set; }

    public decimal MinStock { get; set; }

    public string? StorageLocation { get; set; }

    public decimal Price { get; set; }

    public string? Supplier { get; set; }

    public bool IsActive { get; set; }

    public DateTime CreatedAt { get; set; }

    public DateTime UpdatedAt { get; set; }

    public virtual ICollection<WorkOrderMaterial> WorkOrderMaterials { get; set; } = new List<WorkOrderMaterial>();
}
