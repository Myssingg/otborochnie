using System;

namespace proj.Services;

public static class UserSession
{
    public static Guid UserId { get; private set; }
    public static string FullName { get; private set; } = string.Empty;
    public static string Role { get; private set; } = string.Empty;
    public static Guid? WorkshopId { get; private set; }

    public static bool IsLoggedIn => UserId != Guid.Empty;

    public static void Set(Guid userId, string fullName, string role, Guid? workshopId)
    {
        UserId = userId;
        FullName = fullName;
        Role = role;
        WorkshopId = workshopId;
    }

    public static void Clear()
    {
        UserId = Guid.Empty;
        FullName = string.Empty;
        Role = string.Empty;
        WorkshopId = null;
    }

    public static string GetRoleDisplayName(string role) => role switch
    {
        "admin" => "Администратор",
        "engineer" => "Инженер по ТОиР",
        "master" => "Мастер цеха",
        "brigade_member" => "Член бригады",
        "manager" => "Руководитель",
        _ => role
    };
}