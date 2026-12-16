using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// Состав бригад; пользователь может состоять только в одной бригаде
/// </summary>
public partial class BrigadeMember
{
    public Guid BrigadeId { get; set; }

    public Guid UserId { get; set; }

    /// <summary>
    /// Признак бригадира (по контракту — один бригадир на бригаду, контролируется API)
    /// </summary>
    public bool IsForeman { get; set; }

    public DateTime JoinedAt { get; set; }

    public virtual Brigade Brigade { get; set; } = null!;

    public virtual User User { get; set; } = null!;
}
