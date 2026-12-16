using System;
using System.Linq;
using System.Windows;
using Microsoft.EntityFrameworkCore;
using proj.Services;

namespace proj.Dialogs;

public partial class AssignBrigadeWindow : Window
{
    private sealed class BrigadeOption
    {
        public Guid Id { get; init; }
        public string DisplayText { get; init; } = string.Empty;
    }

    private readonly Guid _workOrderId;

    public AssignBrigadeWindow(Guid workOrderId)
    {
        InitializeComponent();
        _workOrderId = workOrderId;
    }

    private async void Window_Loaded(object sender, RoutedEventArgs e)
    {
        try
        {
            await using var db = AppDb.Create();

            var order = await db.WorkOrders
                .AsNoTracking()
                .Include(w => w.Equipment)
                .FirstOrDefaultAsync(w => w.Id == _workOrderId);

            if (order == null)
            {
                MessageBox.Show("Заявка не найдена.", "Ошибка", MessageBoxButton.OK, MessageBoxImage.Error);
                Close();
                return;
            }

            OrderTitleTextBlock.Text = $"Заявка {order.Number} — {order.Equipment?.Name}";

            var brigades = await db.Brigades
                .AsNoTracking()
                .Include(b => b.Workshop)
                .Where(b => b.IsActive)
                .OrderBy(b => b.Code)
                .ToListAsync();

            var options = brigades.Select(b =>
            {
                var scope = b.Workshop != null ? b.Workshop.Name : "Мобильная бригада";
                var spec = !string.IsNullOrWhiteSpace(b.Specialization) ? $" ({b.Specialization})" : string.Empty;
                return new BrigadeOption
                {
                    Id = b.Id,
                    DisplayText = $"{b.Code} — {b.Name}{spec} [{scope}]"
                };
            }).ToList();

            BrigadesComboBox.ItemsSource = options;

            if (order.BrigadeId.HasValue)
            {
                BrigadesComboBox.SelectedItem = options.FirstOrDefault(x => x.Id == order.BrigadeId.Value);
            }
            if (BrigadesComboBox.SelectedItem == null && options.Count > 0)
            {
                BrigadesComboBox.SelectedIndex = 0;
            }
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                $"Ошибка загрузки списка бригад: {DbSession.GetErrorMessage(ex)}",
                "Ошибка БД",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
    }

    private async void SaveButton_Click(object sender, RoutedEventArgs e)
    {
        if (BrigadesComboBox.SelectedItem is not BrigadeOption selected)
        {
            MessageBox.Show("Выберите бригаду из списка.", "Проверка", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        SaveButton.IsEnabled = false;
        try
        {
            await DbSession.ExecuteInTransactionAsync(async db =>
            {
                var order = await db.WorkOrders.FirstOrDefaultAsync(w => w.Id == _workOrderId);
                if (order == null)
                    throw new InvalidOperationException("Заявка не найдена в базе данных.");

                order.BrigadeId = selected.Id;
                order.Status = "назначена";

                await db.SaveChangesAsync();
                await db.Entry(order).ReloadAsync();
            }, $"Назначена бригада: {selected.DisplayText}");

            DialogResult = true;
            Close();
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                DbSession.GetErrorMessage(ex),
                "Ошибка назначения бригады",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
        finally
        {
            SaveButton.IsEnabled = true;
        }
    }

    private void CancelButton_Click(object sender, RoutedEventArgs e)
    {
        DialogResult = false;
        Close();
    }
}
