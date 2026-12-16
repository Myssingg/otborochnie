using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// Единицы оборудования; удаление запрещено при наличии заявок/графика (RESTRICT)
/// </summary>
public partial class Equipment
{
    public Guid Id { get; set; }

    public string InventoryNumber { get; set; } = null!;

    public string Name { get; set; } = null!;

    public string? Model { get; set; }

    public string? SerialNumber { get; set; }

    public string? Manufacturer { get; set; }

    public DateOnly? WarrantyUntil { get; set; }

    public string? PassportUrl { get; set; }

    public Guid WorkshopId { get; set; }

    /// <summary>
    /// в работе | в ремонте | в простое | выведено из эксплуатации
    /// </summary>
    public string Status { get; set; } = null!;

    /// <summary>
    /// Дата ввода в эксплуатацию (commissioned)
    /// </summary>
    public DateOnly CommissionedAt { get; set; }

    /// <summary>
    /// Дата начала эксплуатации; не позже CURRENT_DATE
    /// </summary>
    public DateOnly PutIntoOperationAt { get; set; }

    public DateOnly? DecommissionedAt { get; set; }

    public Guid? CreatedBy { get; set; }

    public Guid? UpdatedBy { get; set; }

    public DateTime CreatedAt { get; set; }

    public DateTime UpdatedAt { get; set; }

    public virtual User? CreatedByNavigation { get; set; }

    public virtual ICollection<EquipmentStatusHistory> EquipmentStatusHistories { get; set; } = new List<EquipmentStatusHistory>();

    public virtual ICollection<MaintenanceSchedule> MaintenanceSchedules { get; set; } = new List<MaintenanceSchedule>();

    public virtual User? UpdatedByNavigation { get; set; }

    public virtual ICollection<WorkOrder> WorkOrders { get; set; } = new List<WorkOrder>();

    public virtual Workshop Workshop { get; set; } = null!;
}
