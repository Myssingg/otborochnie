using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// Refresh-токены (хранится SHA-256 хеш); ротация и отзыв — API
/// </summary>
public partial class RefreshToken
{
    public Guid Id { get; set; }

    public Guid UserId { get; set; }

    public string TokenHash { get; set; } = null!;

    public DateTime ExpiresAt { get; set; }

    public DateTime? RevokedAt { get; set; }

    public DateTime CreatedAt { get; set; }

    public virtual User User { get; set; } = null!;
}
