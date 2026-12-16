using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using Microsoft.EntityFrameworkCore;
using proj.Models;
using proj.Services;

namespace proj.Dialogs;

public partial class CompleteOrderWindow : Window
{
    private sealed class MaterialOption
    {
        public Guid Id { get; init; }
        public string Code { get; init; } = string.Empty;
        public string Name { get; init; } = string.Empty;
        public string Unit { get; init; } = string.Empty;
        public decimal StockQuantity { get; init; }
        public decimal Price { get; init; }
        public string DisplayText { get; init; } = string.Empty;
    }

    private sealed class SelectedMaterialRow
    {
        public Guid MaterialId { get; init; }
        public string Code { get; init; } = string.Empty;
        public string Name { get; init; } = string.Empty;
        public string Unit { get; init; } = string.Empty;
        public decimal Quantity { get; set; }
        public decimal Price { get; init; }
        public string QuantityText => $"{Quantity:0.###} {Unit}";
        public string PriceText => $"{Price:0.00} ₽";
        public string TotalText => $"{(Quantity * Price):0.00} ₽";
    }

    private readonly Guid _workOrderId;
    private readonly ObservableCollection<SelectedMaterialRow> _selectedMaterials = new();

    public CompleteOrderWindow(Guid workOrderId)
    {
        InitializeComponent();
        _workOrderId = workOrderId;
        SelectedMaterialsDataGrid.ItemsSource = _selectedMaterials;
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

            OrderInfoTextBlock.Text = $"Заявка {order.Number} — {order.Equipment?.InventoryNumber} {order.Equipment?.Name}";

            var materials = await db.Materials
                .AsNoTracking()
                .Where(m => m.IsActive)
                .OrderBy(m => m.Code)
                .ToListAsync();

            var options = materials.Select(m => new MaterialOption
            {
                Id = m.Id,
                Code = m.Code,
                Name = m.Name,
                Unit = m.Unit,
                StockQuantity = m.StockQuantity,
                Price = m.Price,
                DisplayText = $"{m.Code} — {m.Name} (остаток: {m.StockQuantity:0.###} {m.Unit}, {m.Price:0.00} ₽)"
            }).ToList();

            MaterialComboBox.ItemsSource = options;
            if (options.Count > 0)
                MaterialComboBox.SelectedIndex = 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                $"Ошибка загрузки данных: {DbSession.GetErrorMessage(ex)}",
                "Ошибка БД",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
    }

    private void AddMaterialButton_Click(object sender, RoutedEventArgs e)
    {
        if (MaterialComboBox.SelectedItem is not MaterialOption mat)
        {
            MessageBox.Show("Выберите материал из списка.", "Проверка", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        var qtyRaw = QuantityTextBox.Text?.Trim().Replace(',', '.');
        if (!decimal.TryParse(qtyRaw, NumberStyles.Any, CultureInfo.InvariantCulture, out var qty) || qty <= 0)
        {
            MessageBox.Show("Укажите корректное количество больше нуля.", "Проверка", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        var existing = _selectedMaterials.FirstOrDefault(x => x.MaterialId == mat.Id);
        if (existing != null)
        {
            existing.Quantity += qty;
            SelectedMaterialsDataGrid.Items.Refresh();
        }
        else
        {
            _selectedMaterials.Add(new SelectedMaterialRow
            {
                MaterialId = mat.Id,
                Code = mat.Code,
                Name = mat.Name,
                Unit = mat.Unit,
                Quantity = qty,
                Price = mat.Price
            });
        }

        QuantityTextBox.Text = "1";
    }

    private void RemoveMaterialButton_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is SelectedMaterialRow row)
        {
            _selectedMaterials.Remove(row);
        }
    }

    private async void CompleteButton_Click(object sender, RoutedEventArgs e)
    {
        var report = ReportTextBox.Text?.Trim();
        if (string.IsNullOrWhiteSpace(report))
        {
            MessageBox.Show("Заполните отчёт о выполненных работах.", "Проверка", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        CompleteButton.IsEnabled = false;
        try
        {
            await DbSession.ExecuteInTransactionAsync(async db =>
            {
                // 1. Сначала списываем материалы (пока заявка ещё в статусе "в работе")
                if (_selectedMaterials.Count > 0)
                {
                    var materialIds = _selectedMaterials.Select(x => x.MaterialId).ToList();
                    var dbMaterials = await db.Materials
                        .AsNoTracking()
                        .Where(m => materialIds.Contains(m.Id))
                        .ToDictionaryAsync(m => m.Id);

                    foreach (var item in _selectedMaterials)
                    {
                        if (!dbMaterials.TryGetValue(item.MaterialId, out var mat))
                            throw new InvalidOperationException($"Материал {item.Code} не найден в БД.");

                        db.WorkOrderMaterials.Add(new WorkOrderMaterial
                        {
                            WorkOrderId = _workOrderId,
                            MaterialId = mat.Id,
                            Quantity = item.Quantity,
                            UnitPrice = mat.Price,
                            WrittenOffBy = UserSession.UserId
                        });
                    }

                    await db.SaveChangesAsync();
                }

                // 2. Затем обновляем отчёт и переводим заявку в статус "выполнена"
                var order = await db.WorkOrders.FirstOrDefaultAsync(w => w.Id == _workOrderId);
                if (order == null)
                    throw new InvalidOperationException("Заявка не найдена.");

                order.Report = report;
                order.Status = "выполнена";

                await db.SaveChangesAsync();
                await db.Entry(order).ReloadAsync();
            }, "Работы выполнены");

            MessageBox.Show("Заявка успешно выполнена!", "Успех", MessageBoxButton.OK, MessageBoxImage.Information);
            DialogResult = true;
            Close();
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                DbSession.GetErrorMessage(ex),
                "Ошибка завершения заявки",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
        finally
        {
            CompleteButton.IsEnabled = true;
        }
    }

    private void CancelButton_Click(object sender, RoutedEventArgs e)
    {
        DialogResult = false;
        Close();
    }
}

