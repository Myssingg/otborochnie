using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Microsoft.EntityFrameworkCore;
using proj.Services;

namespace proj.Views;

public partial class MaterialsView : UserControl
{
    private sealed class MaterialRow
    {
        public Guid Id { get; init; }
        public string Code { get; init; } = string.Empty;
        public string Name { get; init; } = string.Empty;
        public string Unit { get; init; } = string.Empty;
        public string StockText { get; init; } = string.Empty;
        public string MinStockText { get; init; } = string.Empty;
        public string StorageLocation { get; init; } = string.Empty;
        public string PriceText { get; init; } = string.Empty;
        public bool IsLowStock { get; init; }
        public string BadgeText { get; init; } = string.Empty;
        public Brush BadgeBg { get; init; } = Brushes.Transparent;
        public Brush BadgeFg { get; init; } = Brushes.Black;
    }

    private List<MaterialRow> _allMaterials = new();
    private bool _isInitializing = true;

    public MaterialsView()
    {
        InitializeComponent();
    }

    private async void UserControl_Loaded(object sender, RoutedEventArgs e)
    {
        if (!_isInitializing)
            return;

        await LoadDataAsync();
        _isInitializing = false;
    }

    public async Task LoadDataAsync()
    {
        try
        {
            await using var db = AppDb.Create();
            var materials = await db.Materials
                .AsNoTracking()
                .Where(m => m.IsActive)
                .OrderBy(m => m.Code)
                .ToListAsync();

            var lowBg = new SolidColorBrush(Color.FromRgb(254, 226, 226));
            var lowFg = new SolidColorBrush(Color.FromRgb(153, 27, 27));
            var okBg = new SolidColorBrush(Color.FromRgb(220, 252, 231));
            var okFg = new SolidColorBrush(Color.FromRgb(22, 101, 52));

            _allMaterials = materials.Select(m =>
            {
                var isLow = m.StockQuantity <= m.MinStock;
                return new MaterialRow
                {
                    Id = m.Id,
                    Code = m.Code,
                    Name = m.Name,
                    Unit = m.Unit,
                    StockText = $"{m.StockQuantity:0.###}",
                    MinStockText = $"{m.MinStock:0.###}",
                    StorageLocation = string.IsNullOrWhiteSpace(m.StorageLocation) ? "—" : m.StorageLocation,
                    PriceText = $"{m.Price:0.00} ₽",
                    IsLowStock = isLow,
                    BadgeText = isLow ? "Низкий остаток" : "В норме",
                    BadgeBg = isLow ? lowBg : okBg,
                    BadgeFg = isLow ? lowFg : okFg
                };
            }).ToList();

            ApplyFilters();
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                $"Ошибка загрузки материалов: {DbSession.GetErrorMessage(ex)}",
                "Ошибка БД",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
    }

    private void ApplyFilters()
    {
        IEnumerable<MaterialRow> query = _allMaterials;

        if (LowStockOnlyCheckBox.IsChecked == true)
        {
            query = query.Where(x => x.IsLowStock);
        }

        var search = SearchTextBox.Text?.Trim();
        if (!string.IsNullOrEmpty(search))
        {
            query = query.Where(x =>
                x.Code.Contains(search, StringComparison.OrdinalIgnoreCase) ||
                x.Name.Contains(search, StringComparison.OrdinalIgnoreCase) ||
                x.StorageLocation.Contains(search, StringComparison.OrdinalIgnoreCase));
        }

        var result = query.ToList();
        var lowCount = _allMaterials.Count(x => x.IsLowStock);

        MaterialsDataGrid.ItemsSource = result;
        SummaryTextBlock.Text = $"Показано позиций: {result.Count} из {_allMaterials.Count} (с низким остатком: {lowCount})";
    }

    private void SearchTextBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (!_isInitializing)
            ApplyFilters();
    }

    private void LowStockOnlyCheckBox_Changed(object sender, RoutedEventArgs e)
    {
        if (!_isInitializing)
            ApplyFilters();
    }

    private async void RefreshButton_Click(object sender, RoutedEventArgs e)
    {
        await LoadDataAsync();
    }
}


