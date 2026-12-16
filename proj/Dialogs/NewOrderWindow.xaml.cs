using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Microsoft.EntityFrameworkCore;
using proj.Models;
using proj.Services;

namespace proj.Dialogs;

public partial class NewOrderWindow : Window
{
    private sealed class EquipmentOption
    {
        public Guid Id { get; init; }
        public string DisplayText { get; init; } = string.Empty;
    }

    private sealed class MaintenanceTypeOption
    {
        public Guid? Id { get; init; }
        public string DisplayText { get; init; } = string.Empty;
    }

    public Guid CreatedOrderId { get; private set; }

    public NewOrderWindow()
    {
        InitializeComponent();
    }

    private async void Window_Loaded(object sender, RoutedEventArgs e)
    {
        OrderTypeComboBox.ItemsSource = new List<string> { "аварийная", "текущая", "плановая" };
        OrderTypeComboBox.SelectedIndex = 0;

        PriorityComboBox.ItemsSource = new List<string> { "низкий", "средний", "высокий", "критический" };
        PriorityComboBox.SelectedItem = "высокий";

        var now = DateTime.Now.AddMinutes(10);
        PlannedStartDatePicker.SelectedDate = now.Date;
        PlannedStartTimeTextBox.Text = now.ToString("HH:mm");

        var end = now.AddHours(4);
        PlannedEndDatePicker.SelectedDate = end.Date;
        PlannedEndTimeTextBox.Text = end.ToString("HH:mm");

        try
        {
            await using var db = AppDb.Create();

            var equipment = await db.Equipment
                .AsNoTracking()
                .Include(eq => eq.Workshop)
                .Where(eq => eq.Status != "выведено из эксплуатации")
                .OrderBy(eq => eq.InventoryNumber)
                .ToListAsync();

            var eqOptions = equipment.Select(eq => new EquipmentOption
            {
                Id = eq.Id,
                DisplayText = $"{eq.InventoryNumber} — {eq.Name} ({eq.Workshop?.Name ?? "—"}) [{eq.Status}]"
            }).ToList();

            EquipmentComboBox.ItemsSource = eqOptions;
            if (eqOptions.Count > 0)
                EquipmentComboBox.SelectedIndex = 0;

            var mTypes = await db.MaintenanceTypes
                .AsNoTracking()
                .Where(mt => mt.IsActive)
                .OrderBy(mt => mt.Code)
                .ToListAsync();

            var mtOptions = new List<MaintenanceTypeOption>
            {
                new() { Id = null, DisplayText = "— Не выбран —" }
            };
            mtOptions.AddRange(mTypes.Select(mt => new MaintenanceTypeOption
            {
                Id = mt.Id,
                DisplayText = $"{mt.Code} — {mt.Name}"
            }));

            MaintenanceTypeComboBox.ItemsSource = mtOptions;
            MaintenanceTypeComboBox.SelectedIndex = 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                $"Ошибка загрузки справочников: {DbSession.GetErrorMessage(ex)}",
                "Ошибка БД",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
    }

    private void OrderTypeComboBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (OrderTypeComboBox.SelectedItem is not string selectedType)
            return;

        if (selectedType == "аварийная")
        {
            ReasonLabelTextBlock.Text = "Причина отказа * (обязательно для аварийной)";
            ReasonLabelTextBlock.Foreground = new SolidColorBrush(Color.FromRgb(185, 28, 28));
            if (PriorityComboBox.ItemsSource != null)
                PriorityComboBox.SelectedItem = "высокий";
        }
        else
        {
            ReasonLabelTextBlock.Text = "Причина (необязательно)";
            ReasonLabelTextBlock.Foreground = (Brush)FindResource("TextSecondaryBrush");
        }
    }

    private async void SaveButton_Click(object sender, RoutedEventArgs e)
    {
        if (EquipmentComboBox.SelectedItem is not EquipmentOption eqOption)
        {
            MessageBox.Show("Выберите оборудование.", "Проверка", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        if (OrderTypeComboBox.SelectedItem is not string orderType ||
            PriorityComboBox.SelectedItem is not string priority)
        {
            MessageBox.Show("Укажите тип и приоритет заявки.", "Проверка", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        var description = DescriptionTextBox.Text?.Trim();
        if (string.IsNullOrWhiteSpace(description))
        {
            MessageBox.Show("Заполните описание работ.", "Проверка", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        var reason = string.IsNullOrWhiteSpace(ReasonTextBox.Text) ? null : ReasonTextBox.Text.Trim();
        if (orderType == "аварийная" && string.IsNullOrWhiteSpace(reason))
        {
            MessageBox.Show("Для аварийной заявки обязательно укажите причину отказа.", "Проверка", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        if (!TryCombineDateTime(PlannedStartDatePicker.SelectedDate, PlannedStartTimeTextBox.Text, out var plannedStartUtc) ||
            !TryCombineDateTime(PlannedEndDatePicker.SelectedDate, PlannedEndTimeTextBox.Text, out var plannedEndUtc))
        {
            MessageBox.Show("Проверьте формат плановых дат и времени (время в формате ЧЧ:ММ, например 14:30).", "Проверка", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        var maintenanceTypeId = (MaintenanceTypeComboBox.SelectedItem as MaintenanceTypeOption)?.Id;

        SaveButton.IsEnabled = false;
        try
        {
            WorkOrder? createdOrder = null;

            await DbSession.ExecuteInTransactionAsync(async db =>
            {
                createdOrder = new WorkOrder
                {
                    EquipmentId = eqOption.Id,
                    OrderType = orderType,
                    Priority = priority,
                    Status = "создана",
                    Description = description,
                    Reason = reason,
                    CreatedBy = UserSession.UserId,
                    MasterId = UserSession.UserId,
                    MaintenanceTypeId = maintenanceTypeId,
                    PlannedStartAt = plannedStartUtc,
                    PlannedEndAt = plannedEndUtc
                };

                db.WorkOrders.Add(createdOrder);
                await db.SaveChangesAsync();
                await db.Entry(createdOrder).ReloadAsync();
            }, "Создание заявки");

            if (createdOrder != null)
            {
                CreatedOrderId = createdOrder.Id;
                MessageBox.Show(
                    $"Заявка {createdOrder.Number} успешно создана!",
                    "Успех",
                    MessageBoxButton.OK,
                    MessageBoxImage.Information);
                DialogResult = true;
                Close();
            }
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                DbSession.GetErrorMessage(ex),
                "Ошибка создания заявки",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
        finally
        {
            SaveButton.IsEnabled = true;
        }
    }

    private static bool TryCombineDateTime(DateTime? date, string? timeText, out DateTime utcResult)
    {
        utcResult = default;
        if (!date.HasValue || string.IsNullOrWhiteSpace(timeText))
            return false;

        if (!TimeSpan.TryParseExact(timeText.Trim(), new[] { @"hh\:mm", @"h\:mm" }, CultureInfo.InvariantCulture, out var time))
            return false;

        var local = DateTime.SpecifyKind(date.Value.Date.Add(time), DateTimeKind.Local);
        utcResult = local.ToUniversalTime();
        return true;
    }

    private void CancelButton_Click(object sender, RoutedEventArgs e)
    {
        DialogResult = false;
        Close();
    }
}
