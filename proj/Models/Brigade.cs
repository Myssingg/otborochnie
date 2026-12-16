using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// Ремонтные бригады; workshop_id IS NULL — мобильная бригада
/// </summary>
public partial class Brigade
{
    public Guid Id { get; set; }

    public string Code { get; set; } = null!;

    public string Name { get; set; } = null!;

    public string? Specialization { get; set; }

    public Guid? WorkshopId { get; set; }

    public bool IsActive { get; set; }

    public DateTime CreatedAt { get; set; }

    public DateTime UpdatedAt { get; set; }

    public virtual ICollection<BrigadeMember> BrigadeMembers { get; set; } = new List<BrigadeMember>();

    public virtual ICollection<MaintenanceSchedule> MaintenanceSchedules { get; set; } = new List<MaintenanceSchedule>();

    public virtual ICollection<WorkOrder> WorkOrders { get; set; } = new List<WorkOrder>();

    public virtual Workshop? Workshop { get; set; }
}
