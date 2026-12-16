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

public partial class EquipmentView : UserControl
{
    private sealed class WorkshopFilterItem
    {
        public Guid? Id { get; init; }
        public string Name { get; init; } = string.Empty;
    }

    private sealed class EquipmentRow
    {
        public Guid Id { get; init; }
        public string InventoryNumber { get; init; } = string.Empty;
        public string Name { get; init; } = string.Empty;
        public string Model { get; init; } = string.Empty;
        public Guid WorkshopId { get; init; }
        public string WorkshopName { get; init; } = string.Empty;
        public string Status { get; init; } = string.Empty;
        public string PutIntoOperationText { get; init; } = string.Empty;
        public Brush StatusBg { get; init; } = Brushes.Transparent;
        public Brush StatusFg { get; init; } = Brushes.Black;
    }

    private List<EquipmentRow> _allItems = new();
    private bool _isInitializing = true;

    public EquipmentView()
    {
        InitializeComponent();
    }

    private async void UserControl_Loaded(object sender, RoutedEventArgs e)
    {
        if (!_isInitializing)
            return;

        StatusFilterComboBox.ItemsSource = new List<string>
        {
            "Все статусы",
            "в работе",
            "в ремонте",
            "в простое",
            "выведено из эксплуатации"
        };
        StatusFilterComboBox.SelectedIndex = 0;

        await LoadDataAsync();
        _isInitializing = false;
    }

    public async Task LoadDataAsync()
    {
        try
        {
            await using var db = AppDb.Create();

            var workshops = await db.Workshops
                .AsNoTracking()
                .OrderBy(w => w.Name)
                .ToListAsync();

            var selectedWorkshopId = (WorkshopFilterComboBox.SelectedItem as WorkshopFilterItem)?.Id;

            var workshopItems = new List<WorkshopFilterItem>
            {
                new() { Id = null, Name = "Все цеха" }
            };
            workshopItems.AddRange(workshops.Select(w => new WorkshopFilterItem
            {
                Id = w.Id,
                Name = w.Name
            }));

            WorkshopFilterComboBox.ItemsSource = workshopItems;
            WorkshopFilterComboBox.SelectedItem = workshopItems.FirstOrDefault(x => x.Id == selectedWorkshopId)
                                                  ?? workshopItems[0];

            var equipmentList = await db.Equipment
                .AsNoTracking()
                .Include(e => e.Workshop)
                .OrderBy(e => e.InventoryNumber)
                .ToListAsync();

            _allItems = equipmentList.Select(e =>
            {
                var (bg, fg) = GetStatusColors(e.Status);
                return new EquipmentRow
                {
                    Id = e.Id,
                    InventoryNumber = e.InventoryNumber,
                    Name = e.Name,
                    Model = e.Model ?? "—",
                    WorkshopId = e.WorkshopId,
                    WorkshopName = e.Workshop?.Name ?? "—",
                    Status = e.Status,
                    PutIntoOperationText = e.PutIntoOperationAt.ToString("dd.MM.yyyy"),
                    StatusBg = bg,
                    StatusFg = fg
                };
            }).ToList();

            ApplyFilters();
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                $"Ошибка загрузки оборудования: {DbSession.GetErrorMessage(ex)}",
                "Ошибка БД",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
    }

    private void ApplyFilters()
    {
        IEnumerable<EquipmentRow> query = _allItems;

        if (WorkshopFilterComboBox.SelectedItem is WorkshopFilterItem wf && wf.Id.HasValue)
        {
            query = query.Where(x => x.WorkshopId == wf.Id.Value);
        }

        if (StatusFilterComboBox.SelectedItem is string status && status != "Все статусы")
        {
            query = query.Where(x => x.Status == status);
        }

        var search = SearchTextBox.Text?.Trim();
        if (!string.IsNullOrEmpty(search))
        {
            query = query.Where(x =>
                x.InventoryNumber.Contains(search, StringComparison.OrdinalIgnoreCase) ||
                x.Name.Contains(search, StringComparison.OrdinalIgnoreCase) ||
                x.Model.Contains(search, StringComparison.OrdinalIgnoreCase));
        }

        var result = query.ToList();
        EquipmentDataGrid.ItemsSource = result;
        CountTextBlock.Text = $"Показано единиц оборудования: {result.Count} из {_allItems.Count}";
    }

    private static (Brush Bg, Brush Fg) GetStatusColors(string status) => status switch
    {
        "в работе" => (new SolidColorBrush(Color.FromRgb(220, 252, 231)), new SolidColorBrush(Color.FromRgb(22, 101, 52))),
        "в ремонте" => (new SolidColorBrush(Color.FromRgb(254, 226, 226)), new SolidColorBrush(Color.FromRgb(153, 27, 27))),
        "в простое" => (new SolidColorBrush(Color.FromRgb(254, 243, 199)), new SolidColorBrush(Color.FromRgb(146, 64, 14))),
        "выведено из эксплуатации" => (new SolidColorBrush(Color.FromRgb(243, 244, 246)), new SolidColorBrush(Color.FromRgb(75, 85, 99))),
        _ => (Brushes.Transparent, Brushes.Black)
    };

    private void Filter_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (!_isInitializing)
            ApplyFilters();
    }

    private void SearchTextBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (!_isInitializing)
            ApplyFilters();
    }

    private void ResetFiltersButton_Click(object sender, RoutedEventArgs e)
    {
        _isInitializing = true;
        WorkshopFilterComboBox.SelectedIndex = 0;
        StatusFilterComboBox.SelectedIndex = 0;
        SearchTextBox.Text = string.Empty;
        _isInitializing = false;
        ApplyFilters();
    }

    private async void RefreshButton_Click(object sender, RoutedEventArgs e)
    {
        await LoadDataAsync();
    }
}
