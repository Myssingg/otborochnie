using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// История изменения статусов оборудования; заполняется триггером trg_equipment_status_history
/// </summary>
public partial class EquipmentStatusHistory
{
    public long Id { get; set; }

    public Guid EquipmentId { get; set; }

    public string? OldStatus { get; set; }

    public string NewStatus { get; set; } = null!;

    public DateTime ChangedAt { get; set; }

    public Guid? ChangedBy { get; set; }

    public Guid? WorkOrderId { get; set; }

    public string? Reason { get; set; }

    public virtual User? ChangedByNavigation { get; set; }

    public virtual Equipment Equipment { get; set; } = null!;

    public virtual WorkOrder? WorkOrder { get; set; }
}
