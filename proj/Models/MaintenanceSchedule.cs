using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// График плановых ТО; запись графика связана с заявкой отношением 0..1—0..1 (work_orders.schedule_id UNIQUE)
/// </summary>
public partial class MaintenanceSchedule
{
    public Guid Id { get; set; }

    public Guid EquipmentId { get; set; }

    public Guid MaintenanceTypeId { get; set; }

    public DateOnly PlannedDate { get; set; }

    /// <summary>
    /// запланировано | назначено | выполняется | выполнено | отменено | просрочено
    /// </summary>
    public string Status { get; set; } = null!;

    public Guid? BrigadeId { get; set; }

    public string? Notes { get; set; }

    public Guid? CreatedBy { get; set; }

    public DateTime CreatedAt { get; set; }

    public DateTime UpdatedAt { get; set; }

    public DateTime? CompletedAt { get; set; }

    public virtual Brigade? Brigade { get; set; }

    public virtual User? CreatedByNavigation { get; set; }

    public virtual Equipment Equipment { get; set; } = null!;

    public virtual MaintenanceType MaintenanceType { get; set; } = null!;

    public virtual WorkOrder? WorkOrder { get; set; }
}
