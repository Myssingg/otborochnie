using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// Пользователи системы; физическое удаление запрещено (деактивация is_active=false)
/// </summary>
public partial class User
{
    public Guid Id { get; set; }

    /// <summary>
    /// Уникальный email, только в нижнем регистре
    /// </summary>
    public string Email { get; set; } = null!;

    public string Phone { get; set; } = null!;

    public string LastName { get; set; } = null!;

    public string FirstName { get; set; } = null!;

    public string? MiddleName { get; set; }

    /// <summary>
    /// PBKDF2$&lt;iterations&gt;$&lt;saltBase64&gt;$&lt;hashBase64&gt; (PBKDF2-HMAC-SHA256)
    /// </summary>
    public string PasswordHash { get; set; } = null!;

    /// <summary>
    /// admin | engineer | master | brigade_member | manager
    /// </summary>
    public string Role { get; set; } = null!;

    /// <summary>
    /// Цех (обязателен для master); для brigade_member привязка через brigade_members
    /// </summary>
    public Guid? WorkshopId { get; set; }

    public bool IsActive { get; set; }

    public DateTime RegisteredAt { get; set; }

    public DateTime UpdatedAt { get; set; }

    public virtual ICollection<AuditLog> AuditLogs { get; set; } = new List<AuditLog>();

    public virtual BrigadeMember? BrigadeMember { get; set; }

    public virtual ICollection<Equipment> EquipmentCreatedByNavigations { get; set; } = new List<Equipment>();

    public virtual ICollection<EquipmentStatusHistory> EquipmentStatusHistories { get; set; } = new List<EquipmentStatusHistory>();

    public virtual ICollection<Equipment> EquipmentUpdatedByNavigations { get; set; } = new List<Equipment>();

    public virtual ICollection<MaintenanceSchedule> MaintenanceSchedules { get; set; } = new List<MaintenanceSchedule>();

    public virtual ICollection<RefreshToken> RefreshTokens { get; set; } = new List<RefreshToken>();

    public virtual ICollection<ReportLink> ReportLinks { get; set; } = new List<ReportLink>();

    public virtual ICollection<WorkOrder> WorkOrderCreatedByNavigations { get; set; } = new List<WorkOrder>();

    public virtual ICollection<WorkOrder> WorkOrderMasters { get; set; } = new List<WorkOrder>();

    public virtual ICollection<WorkOrderMaterial> WorkOrderMaterials { get; set; } = new List<WorkOrderMaterial>();

    public virtual ICollection<WorkOrderStatusHistory> WorkOrderStatusHistories { get; set; } = new List<WorkOrderStatusHistory>();

    public virtual Workshop? Workshop { get; set; }
}
