using System;
using System.Threading.Tasks;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using proj.Models;

namespace proj.Services;

public static class DbSession
{
    /// <summary>
    /// Выполняет изменения в БД в рамках транзакции с передачей контекста пользователя в PostgreSQL (для триггеров).
    /// </summary>
    public static async Task ExecuteInTransactionAsync(Func<ToirProfContext, Task> action, string? statusComment = null)
    {
        if (!UserSession.IsLoggedIn)
            throw new InvalidOperationException("Пользователь не авторизован в системе.");

        await using var db = AppDb.Create();
        await using var tx = await db.Database.BeginTransactionAsync();

        await db.Database.ExecuteSqlRawAsync(
            "SELECT set_config('app.current_user_id', {0}, true)",
            UserSession.UserId.ToString());

        await db.Database.ExecuteSqlRawAsync(
            "SELECT set_config('app.current_user_role', {0}, true)",
            UserSession.Role);

        if (!string.IsNullOrWhiteSpace(statusComment))
        {
            await db.Database.ExecuteSqlRawAsync(
                "SELECT set_config('app.last_status_comment', {0}, true)",
                statusComment);
        }

        await action(db);

        await db.SaveChangesAsync();
        await tx.CommitAsync();
    }

    /// <summary>
    /// Извлекает понятное сообщение об ошибке из исключений EF Core и PostgreSQL.
    /// </summary>
    public static string GetErrorMessage(Exception ex)
    {
        Exception? current = ex;
        while (current != null)
        {
            if (current is PostgresException pgEx)
            {
                return !string.IsNullOrWhiteSpace(pgEx.MessageText)
                    ? pgEx.MessageText
                    : pgEx.Message;
            }
            current = current.InnerException;
        }

        return ex.Message;
    }
}
