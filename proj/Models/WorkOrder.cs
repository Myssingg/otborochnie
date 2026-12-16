using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// Заявки на ТО/ремонт; номер генерируется триггером, статусы — русские строки
/// </summary>
public partial class WorkOrder
{
    public Guid Id { get; set; }

    /// <summary>
    /// Уникальный номер Z-&lt;год&gt;-&lt;порядковый номер 4+ цифры&gt;; генерируется trg_work_orders_number при NULL/пустом
    /// </summary>
    public string Number { get; set; } = null!;

    public string OrderType { get; set; } = null!;

    public string Priority { get; set; } = null!;

    /// <summary>
    /// создана | назначена | в работе | ожидает материалов | выполнена | закрыта | отменена
    /// </summary>
    public string Status { get; set; } = null!;

    public Guid EquipmentId { get; set; }

    public Guid? MaintenanceTypeId { get; set; }

    /// <summary>
    /// Запись графика, из которой создана заявка (не более одной заявки на запись)
    /// </summary>
    public Guid? ScheduleId { get; set; }

    public string Description { get; set; } = null!;

    public string? Reason { get; set; }

    public Guid CreatedBy { get; set; }

    public Guid? MasterId { get; set; }

    public Guid? BrigadeId { get; set; }

    /// <summary>
    /// Плановая дата начала; не раньше created_at (проверяется триггером trg_work_orders_dates)
    /// </summary>
    public DateTime? PlannedStartAt { get; set; }

    public DateTime? PlannedEndAt { get; set; }

    public DateTime? ActualStartAt { get; set; }

    public DateTime? ActualEndAt { get; set; }

    public string? Report { get; set; }

    public string? CancellationReason { get; set; }

    public DateTime CreatedAt { get; set; }

    public DateTime UpdatedAt { get; set; }

    public virtual Brigade? Brigade { get; set; }

    public virtual User CreatedByNavigation { get; set; } = null!;

    public virtual Equipment Equipment { get; set; } = null!;

    public virtual ICollection<EquipmentStatusHistory> EquipmentStatusHistories { get; set; } = new List<EquipmentStatusHistory>();

    public virtual MaintenanceType? MaintenanceType { get; set; }

    public virtual User? Master { get; set; }

    public virtual MaintenanceSchedule? Schedule { get; set; }

    public virtual ICollection<WorkOrderMaterial> WorkOrderMaterials { get; set; } = new List<WorkOrderMaterial>();

    public virtual ICollection<WorkOrderStatusHistory> WorkOrderStatusHistories { get; set; } = new List<WorkOrderStatusHistory>();
}
