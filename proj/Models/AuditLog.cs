using System;
using System.Collections.Generic;
using System.Net;

namespace proj.Models;

/// <summary>
/// Журнал аудита изменений; заполняется триггерами trg_audit_*; пользователь — из GUC app.current_user_id
/// </summary>
public partial class AuditLog
{
    public long Id { get; set; }

    public Guid? UserId { get; set; }

    /// <summary>
    /// equipment | work_order | work_order_material | maintenance_schedule | maintenance_type | material | user | brigade
    /// </summary>
    public string EntityType { get; set; } = null!;

    /// <summary>
    /// Идентификатор сущности (uuid в текстовом виде)
    /// </summary>
    public string? EntityId { get; set; }

    public string Action { get; set; } = null!;

    public string? OldValue { get; set; }

    public string? NewValue { get; set; }

    public DateTime OccurredAt { get; set; }

    public IPAddress? IpAddress { get; set; }

    public virtual User? User { get; set; }
}
