using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// Временные ссылки на отчёты (TTL 15 секунд, контролируется API)
/// </summary>
public partial class ReportLink
{
    public Guid Id { get; set; }

    public string Token { get; set; } = null!;

    /// <summary>
    /// equipment | work-order | workshop | materials | brigade
    /// </summary>
    public string ReportType { get; set; } = null!;

    public string? Params { get; set; }

    public Guid? CreatedBy { get; set; }

    public DateTime ExpiresAt { get; set; }

    public DateTime CreatedAt { get; set; }

    public virtual User? CreatedByNavigation { get; set; }
}
