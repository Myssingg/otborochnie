using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using Microsoft.EntityFrameworkCore;
using proj.Services;

namespace proj.Views;

public partial class LoginWindow : Window
{
    private sealed class UserItem
    {
        public Guid Id { get; init; }
        public string FullName { get; init; } = string.Empty;
        public string Role { get; init; } = string.Empty;
        public Guid? WorkshopId { get; init; }
        public string DisplayText { get; init; } = string.Empty;
    }

    public LoginWindow()
    {
        InitializeComponent();
    }

    private async void Window_Loaded(object sender, RoutedEventArgs e)
    {
        LoginButton.IsEnabled = false;
        StatusTextBlock.Text = "Загрузка пользователей из БД...";
        StatusTextBlock.Foreground = System.Windows.Media.Brushes.Gray;

        try
        {
            await using var db = AppDb.Create();
            var users = await db.Users
                .AsNoTracking()
                .Where(u => u.IsActive)
                .OrderBy(u => u.LastName)
                .ThenBy(u => u.FirstName)
                .ToListAsync();

            var items = users.Select(u =>
            {
                var fullName = string.Join(" ", new[] { u.LastName, u.FirstName, u.MiddleName }
                    .Where(s => !string.IsNullOrWhiteSpace(s)));

                var roleTitle = UserSession.GetRoleDisplayName(u.Role);

                return new UserItem
                {
                    Id = u.Id,
                    FullName = fullName,
                    Role = u.Role,
                    WorkshopId = u.WorkshopId,
                    DisplayText = $"{fullName} — {roleTitle} ({u.Email})"
                };
            }).ToList();

            UsersComboBox.ItemsSource = items;

            // По умолчанию выбираем master1@toir-prof.ru, если он есть в базе
            var defaultMaster = items.FirstOrDefault(x => x.DisplayText.Contains("master1@toir-prof.ru"));
            if (defaultMaster != null)
                UsersComboBox.SelectedItem = defaultMaster;
            else if (items.Count > 0)
                UsersComboBox.SelectedIndex = 0;

            StatusTextBlock.Text = string.Empty;
            LoginButton.IsEnabled = items.Count > 0;
        }
        catch (Exception ex)
        {
            StatusTextBlock.Foreground = System.Windows.Media.Brushes.Crimson;
            StatusTextBlock.Text = $"Ошибка подключения к БД: {DbSession.GetErrorMessage(ex)}";
        }
    }

    private void LoginButton_Click(object sender, RoutedEventArgs e)
    {
        if (UsersComboBox.SelectedItem is not UserItem selected)
        {
            MessageBox.Show("Выберите пользователя из списка.", "Внимание", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        UserSession.Set(selected.Id, selected.FullName, selected.Role, selected.WorkshopId);

        var mainWindow = new MainWindow();
        mainWindow.Show();
        Close();
    }
}
