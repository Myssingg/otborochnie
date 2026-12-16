using proj.Models;

namespace proj.Services;

public static class AppDb
{
    public static ToirProfContext Create() => new ToirProfContext();
}
