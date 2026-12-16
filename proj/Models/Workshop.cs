using System;
using System.Collections.Generic;

namespace proj.Models;

/// <summary>
/// Производственные цеха предприятия (справочник)
/// </summary>
public partial class Workshop
{
    public Guid Id { get; set; }

    public string Code { get; set; } = null!;

    public string Name { get; set; } = null!;

    public string? Description { get; set; }

    public DateTime CreatedAt { get; set; }

    public virtual ICollection<Brigade> Brigades { get; set; } = new List<Brigade>();

    public virtual ICollection<Equipment> Equipment { get; set; } = new List<Equipment>();

    public virtual ICollection<User> Users { get; set; } = new List<User>();
}
