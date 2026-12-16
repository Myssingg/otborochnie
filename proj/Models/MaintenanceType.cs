using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// Справочник видов ТОиР (TO-1..TO-4 — периодические, TP/KR — по факту)
/// </summary>
public partial class MaintenanceType
{
    public Guid Id { get; set; }

    public string Code { get; set; } = null!;

    public string Name { get; set; } = null!;

    public string? Description { get; set; }

    /// <summary>
    /// Периодичность (число); NULL вместе с periodicity_unit — непериодический вид (TP/KR)
    /// </summary>
    public int? PeriodicityValue { get; set; }

    /// <summary>
    /// дни | моточасы; моточасы в расчёте дат не используются (см. DATABASE.md)
    /// </summary>
    public string? PeriodicityUnit { get; set; }

    public decimal PlannedDurationHours { get; set; }

    public bool RequiresShutdown { get; set; }

    public bool IsActive { get; set; }

    public DateTime CreatedAt { get; set; }

    public DateTime UpdatedAt { get; set; }

    public virtual ICollection<MaintenanceSchedule> MaintenanceSchedules { get; set; } = new List<MaintenanceSchedule>();

    public virtual ICollection<WorkOrder> WorkOrders { get; set; } = new List<WorkOrder>();
}
