using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// Списанные по заявке материалы; INSERT уменьшает остаток, DELETE возвращает; UPDATE запрещён
/// </summary>
public partial class WorkOrderMaterial
{
    public Guid Id { get; set; }

    public Guid WorkOrderId { get; set; }

    public Guid MaterialId { get; set; }

    public decimal Quantity { get; set; }

    /// <summary>
    /// Цена на момент списания (из materials.price, если не передана)
    /// </summary>
    public decimal UnitPrice { get; set; }

    /// <summary>
    /// Генерируемое поле: round(quantity * unit_price, 2)
    /// </summary>
    public decimal? Total { get; set; }

    public DateTime WrittenOffAt { get; set; }

    public Guid? WrittenOffBy { get; set; }

    public virtual Material Material { get; set; } = null!;

    public virtual WorkOrder WorkOrder { get; set; } = null!;

    public virtual User? WrittenOffByNavigation { get; set; }
}
