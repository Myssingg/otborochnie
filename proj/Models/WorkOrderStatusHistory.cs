using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// История статусов заявок; заполняется триггером trg_work_orders_status_history, comment — из GUC app.last_status_comment
/// </summary>
public partial class WorkOrderStatusHistory
{
    public long Id { get; set; }

    public Guid WorkOrderId { get; set; }

    public string? OldStatus { get; set; }

    public string NewStatus { get; set; } = null!;

    public DateTime ChangedAt { get; set; }

    public Guid? ChangedBy { get; set; }

    public string? Comment { get; set; }

    public virtual User? ChangedByNavigation { get; set; }

    public virtual WorkOrder WorkOrder { get; set; } = null!;
}
