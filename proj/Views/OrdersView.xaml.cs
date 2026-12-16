using Microsoft.EntityFrameworkCore;
using proj.Dialogs;
using proj.Services;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace proj.Views;

public partial class OrdersView : UserControl
{
    private sealed class OrderRow
    {
        public Guid Id { get; init; }
        public string Number { get; init; } = string.Empty;
        public string EquipmentDisplay { get; init; } = string.Empty;
        public string OrderType { get; init; } = string.Empty;
        public string Priority { get; init; } = string.Empty;
        public string Status { get; init; } = string.Empty;
        public string BrigadeName { get; init; } = string.Empty;
        public string Description { get; init; } = string.Empty;
        public Brush StatusBg { get; init; } = Brushes.Transparent;
        public Brush StatusFg { get; init; } = Brushes.Black;
    }

    private sealed class HistoryRow
    {
        public string ChangedAtText { get; init; } = string.Empty;
        public string TransitionText { get; init; } = string.Empty;
        public string ChangedByName { get; init; } = string.Empty;
        public string Comment { get; init; } = string.Empty;
    }

    private sealed class MaterialUsageRow
    {
        public string Code { get; init; } = string.Empty;
        public string Name { get; init; } = string.Empty;
        public string QuantityText { get; init; } = string.Empty;
        public string TotalText { get; init; } = string.Empty;
    }

    private List<OrderRow> _allOrders = new();
    private bool _isInitializing = true;

    public OrdersView()
    {
        InitializeComponent();
    }

    private async void UserControl_Loaded(object sender, RoutedEventArgs e)
    {
        if (!_isInitializing)
            return;

        StatusFilterComboBox.ItemsSource = new List<string>
        {
            "Все статусы", "создана", "назначена", "в работе", "ожидает материалов", "выполнена", "закрыта", "отменена"
        };
        StatusFilterComboBox.SelectedIndex = 0;

        TypeFilterComboBox.ItemsSource = new List<string>
        {
            "Все типы", "плановая", "аварийная", "текущая"
        };
        TypeFilterComboBox.SelectedIndex = 0;

        PriorityFilterComboBox.ItemsSource = new List<string>
        {
            "Все приоритеты", "низкий", "средний", "высокий", "критический"
        };
        PriorityFilterComboBox.SelectedIndex = 0;

        await LoadOrdersAsync();
        _isInitializing = false;
    }

    public async Task LoadOrdersAsync(Guid? selectOrderId = null)
    {
        try
        {
            var previouslySelectedId = selectOrderId ?? (OrdersDataGrid.SelectedItem as OrderRow)?.Id;

            await using var db = AppDb.Create();
            var orders = await db.WorkOrders
                .AsNoTracking()
                .Include(w => w.Equipment)
                .Include(w => w.Brigade)
                .OrderByDescending(w => w.CreatedAt)
                .ToListAsync();

            _allOrders = orders.Select(w =>
            {
                var (bg, fg) = GetStatusColors(w.Status);
                var eqText = w.Equipment != null
                    ? $"{w.Equipment.InventoryNumber} — {w.Equipment.Name}"
                    : "—";

                return new OrderRow
                {
                    Id = w.Id,
                    Number = w.Number,
                    EquipmentDisplay = eqText,
                    OrderType = w.OrderType,
                    Priority = w.Priority,
                    Status = w.Status,
                    BrigadeName = w.Brigade?.Name ?? "Не назначена",
                    Description = w.Description ?? string.Empty,
                    StatusBg = bg,
                    StatusFg = fg
                };
            }).ToList();

            ApplyFilters(previouslySelectedId);
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                $"Ошибка загрузки заявок: {DbSession.GetErrorMessage(ex)}",
                "Ошибка БД",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
    }

    private void ApplyFilters(Guid? selectOrderId = null)
    {
        IEnumerable<OrderRow> query = _allOrders;

        if (StatusFilterComboBox.SelectedItem is string status && status != "Все статусы")
            query = query.Where(x => x.Status == status);

        if (TypeFilterComboBox.SelectedItem is string orderType && orderType != "Все типы")
            query = query.Where(x => x.OrderType == orderType);

        if (PriorityFilterComboBox.SelectedItem is string priority && priority != "Все приоритеты")
            query = query.Where(x => x.Priority == priority);

        var search = SearchTextBox.Text?.Trim();
        if (!string.IsNullOrEmpty(search))
        {
            query = query.Where(x =>
                x.Number.Contains(search, StringComparison.OrdinalIgnoreCase) ||
                x.EquipmentDisplay.Contains(search, StringComparison.OrdinalIgnoreCase) ||
                x.Description.Contains(search, StringComparison.OrdinalIgnoreCase));
        }

        var list = query.ToList();
        OrdersDataGrid.ItemsSource = list;
        CountTextBlock.Text = $"Показано заявок: {list.Count} из {_allOrders.Count}";

        if (selectOrderId.HasValue)
        {
            var itemToSelect = list.FirstOrDefault(x => x.Id == selectOrderId.Value);
            if (itemToSelect != null)
            {
                OrdersDataGrid.SelectedItem = itemToSelect;
                OrdersDataGrid.ScrollIntoView(itemToSelect);
            }
        }
        else if (OrdersDataGrid.SelectedItem == null)
        {
            ClearDetails();
        }
    }

    private async void OrdersDataGrid_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (OrdersDataGrid.SelectedItem is not OrderRow selected)
        {
            ClearDetails();
            return;
        }

        UpdateActionButtons(selected.Status);
        await LoadOrderDetailsAsync(selected.Id);
    }

    private async Task LoadOrderDetailsAsync(Guid orderId)
    {
        try
        {
            await using var db = AppDb.Create();
            var order = await db.WorkOrders
                .AsNoTracking()
                .Include(w => w.Equipment)
                    .ThenInclude(eq => eq.Workshop)
                .Include(w => w.Brigade)
                .Include(w => w.Master)
                .Include(w => w.WorkOrderStatusHistories)
                    .ThenInclude(h => h.ChangedByNavigation)
                .Include(w => w.WorkOrderMaterials)
                    .ThenInclude(m => m.Material)
                .FirstOrDefaultAsync(w => w.Id == orderId);

            if (order == null)
            {
                ClearDetails();
                return;
            }

            NoSelectionTextBlock.Visibility = Visibility.Collapsed;
            DetailsScrollViewer.Visibility = Visibility.Visible;

            DetailHeaderTextBlock.Text = $"{order.Number} ({order.OrderType})";
            DetailStatusTextBlock.Text = order.Status;
            var (bg, fg) = GetStatusColors(order.Status);
            DetailStatusBadge.Background = bg;
            DetailStatusTextBlock.Foreground = fg;

            var workshopName = order.Equipment?.Workshop?.Name ?? "—";
            DetailEquipmentTextBlock.Text = order.Equipment != null
                ? $"{order.Equipment.InventoryNumber} — {order.Equipment.Name} ({workshopName})"
                : "Оборудование не указано";

            var masterName = order.Master != null
                ? $"{order.Master.LastName} {order.Master.FirstName}"
                : "—";
            var brigadeName = order.Brigade?.Name ?? "Не назначена";
            DetailMetaTextBlock.Text = $"Приоритет: {order.Priority} | Мастер: {masterName} | Бригада: {brigadeName}";

            var planStart = order.PlannedStartAt?.ToLocalTime().ToString("dd.MM.yyyy HH:mm") ?? "—";
            var planEnd = order.PlannedEndAt?.ToLocalTime().ToString("dd.MM.yyyy HH:mm") ?? "—";
            DetailPlannedDatesTextBlock.Text = $"План: {planStart} — {planEnd}";

            var actStart = order.ActualStartAt?.ToLocalTime().ToString("dd.MM.yyyy HH:mm") ?? "—";
            var actEnd = order.ActualEndAt?.ToLocalTime().ToString("dd.MM.yyyy HH:mm") ?? "—";
            DetailActualDatesTextBlock.Text = $"Факт: {actStart} — {actEnd}";

            DetailDescriptionTextBlock.Text = string.IsNullOrWhiteSpace(order.Description) ? "—" : order.Description;

            if (!string.IsNullOrWhiteSpace(order.CancellationReason))
            {
                ReasonPanel.Visibility = Visibility.Visible;
                ReasonLabelTextBlock.Text = "Причина отмены:";
                DetailReasonTextBlock.Text = order.CancellationReason;
            }
            else if (!string.IsNullOrWhiteSpace(order.Reason))
            {
                ReasonPanel.Visibility = Visibility.Visible;
                ReasonLabelTextBlock.Text = "Причина отказа / создания:";
                DetailReasonTextBlock.Text = order.Reason;
            }
            else
            {
                ReasonPanel.Visibility = Visibility.Collapsed;
            }

            if (!string.IsNullOrWhiteSpace(order.Report))
            {
                ReportPanel.Visibility = Visibility.Visible;
                DetailReportTextBlock.Text = order.Report;
            }
            else
            {
                ReportPanel.Visibility = Visibility.Collapsed;
            }

            HistoryDataGrid.ItemsSource = order.WorkOrderStatusHistories
                .OrderBy(h => h.ChangedAt)
                .Select(h => new HistoryRow
                {
                    ChangedAtText = h.ChangedAt.ToLocalTime().ToString("dd.MM.yyyy HH:mm"),
                    TransitionText = string.IsNullOrEmpty(h.OldStatus)
? $"→ {h.NewStatus}"
: $"{h.OldStatus} → {h.NewStatus}",
                    ChangedByName = h.ChangedByNavigation != null
? $"{h.ChangedByNavigation.LastName} {h.ChangedByNavigation.FirstName}"
: "Система",
                    Comment = h.Comment ?? string.Empty
                })
.ToList();
            MaterialsDataGrid.ItemsSource = order.WorkOrderMaterials
            .OrderBy(m => m.WrittenOffAt)
            .Select(m => new MaterialUsageRow
            {
                Code = m.Material?.Code ?? "—",
                Name = m.Material?.Name ?? "—",
                QuantityText = $"{m.Quantity:0.###} {m.Material?.Unit}".Trim(),
                TotalText = $"{(m.Total ?? m.Quantity * m.UnitPrice):0.00} ₽"
            })
            .ToList();
        }
        catch (Exception ex)
        {
            MessageBox.Show(
            $"Ошибка загрузки деталей заявки: {DbSession.GetErrorMessage(ex)}",
            "Ошибка БД",
            MessageBoxButton.OK,
            MessageBoxImage.Error);
        }
    }
    private void ClearDetails()
    {
        NoSelectionTextBlock.Visibility = Visibility.Visible;
        DetailsScrollViewer.Visibility = Visibility.Collapsed;
        UpdateActionButtons(null);
    }
    private void UpdateActionButtons(string? status)
    {
        AssignBrigadeButton.IsEnabled = status is "создана" or "назначена";
        StartWorkButton.IsEnabled = status is "назначена" or "ожидает материалов";
        CompleteOrderButton.IsEnabled = status is "в работе";
        CloseOrderButton.IsEnabled = status is "выполнена";
        CancelOrderButton.IsEnabled = status is "создана" or "назначена" or "ожидает материалов";
    }
    private static (Brush Bg, Brush Fg) GetStatusColors(string status) => status switch
    {
        "создана" => (new SolidColorBrush(Color.FromRgb(243, 244, 246)), new SolidColorBrush(Color.FromRgb(55, 65, 81))),
        "назначена" => (new SolidColorBrush(Color.FromRgb(219, 234, 254)), new SolidColorBrush(Color.FromRgb(30, 64, 175))),
        "в работе" => (new SolidColorBrush(Color.FromRgb(254, 243, 199)), new SolidColorBrush(Color.FromRgb(146, 64, 14))),
        "ожидает материалов" => (new SolidColorBrush(Color.FromRgb(255, 237, 213)), new SolidColorBrush(Color.FromRgb(154, 52, 18))),
        "выполнена" => (new SolidColorBrush(Color.FromRgb(209, 250, 229)), new SolidColorBrush(Color.FromRgb(6, 95, 70))),
        "закрыта" => (new SolidColorBrush(Color.FromRgb(220, 252, 231)), new SolidColorBrush(Color.FromRgb(22, 101, 52))),
        "отменена" => (new SolidColorBrush(Color.FromRgb(254, 226, 226)), new SolidColorBrush(Color.FromRgb(153, 27, 27))),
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
        StatusFilterComboBox.SelectedIndex = 0;
        TypeFilterComboBox.SelectedIndex = 0;
        PriorityFilterComboBox.SelectedIndex = 0;
        SearchTextBox.Text = string.Empty;
        _isInitializing = false;
        ApplyFilters();
    }
    private async void RefreshButton_Click(object sender, RoutedEventArgs e)
    {
        await LoadOrdersAsync();
    }

    private async void CreateOrderButton_Click(object sender, RoutedEventArgs e)
    {
        var dialog = new NewOrderWindow
        {
            Owner = Window.GetWindow(this)
        };

        if (dialog.ShowDialog() == true)
        {
            await LoadOrdersAsync(dialog.CreatedOrderId);
        }
    }
    private async void AssignBrigadeButton_Click(object sender, RoutedEventArgs e)
    {
        if (OrdersDataGrid.SelectedItem is not OrderRow selected)
            return;

        var dialog = new AssignBrigadeWindow(selected.Id)
        {
            Owner = Window.GetWindow(this)
        };

        if (dialog.ShowDialog() == true)
        {
            await LoadOrdersAsync(selected.Id);
        }
    }

    private async void StartWorkButton_Click(object sender, RoutedEventArgs e)
    {
        if (OrdersDataGrid.SelectedItem is not OrderRow selected)
            return;

        var confirm = MessageBox.Show(
            $"Перевести заявку {selected.Number} в статус «в работе»?",
            "Подтверждение",
            MessageBoxButton.YesNo,
            MessageBoxImage.Question);

        if (confirm != MessageBoxResult.Yes)
            return;

        try
        {
            await DbSession.ExecuteInTransactionAsync(async db =>
            {
                var order = await db.WorkOrders.FirstOrDefaultAsync(w => w.Id == selected.Id);
                if (order == null)
                    throw new InvalidOperationException("Заявка не найдена.");

                order.Status = "в работе";

                await db.SaveChangesAsync();
                await db.Entry(order).ReloadAsync();
            }, "Работы начаты");

            await LoadOrdersAsync(selected.Id);
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                DbSession.GetErrorMessage(ex),
                "Ошибка перевода в работу",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
    }

    private async void CompleteOrderButton_Click(object sender, RoutedEventArgs e)
    {
        if (OrdersDataGrid.SelectedItem is not OrderRow selected)
            return;

        var dialog = new CompleteOrderWindow(selected.Id)
        {
            Owner = Window.GetWindow(this)
        };

        if (dialog.ShowDialog() == true)
        {
            await LoadOrdersAsync(selected.Id);
        }
    }

    private async void CloseOrderButton_Click(object sender, RoutedEventArgs e)
    {
        if (OrdersDataGrid.SelectedItem is not OrderRow selected)
            return;

        var confirm = MessageBox.Show(
            $"Подтвердить проверку и закрыть заявку {selected.Number}?",
            "Закрытие заявки",
            MessageBoxButton.YesNo,
            MessageBoxImage.Question);

        if (confirm != MessageBoxResult.Yes)
            return;

        try
        {
            await DbSession.ExecuteInTransactionAsync(async db =>
            {
                var order = await db.WorkOrders.FirstOrDefaultAsync(w => w.Id == selected.Id);
                if (order == null)
                    throw new InvalidOperationException("Заявка не найдена.");

                order.Status = "закрыта";

                await db.SaveChangesAsync();
                await db.Entry(order).ReloadAsync();
            }, "Заявка проверена и закрыта мастером");

            await LoadOrdersAsync(selected.Id);
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                DbSession.GetErrorMessage(ex),
                "Ошибка закрытия заявки",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
    }

    private async void CancelOrderButton_Click(object sender, RoutedEventArgs e)
    {
        if (OrdersDataGrid.SelectedItem is not OrderRow selected)
            return;

        var reason = AskCancellationReason(selected.Number);
        if (reason == null)
            return;

        try
        {
            await DbSession.ExecuteInTransactionAsync(async db =>
            {
                var order = await db.WorkOrders.FirstOrDefaultAsync(w => w.Id == selected.Id);
                if (order == null)
                    throw new InvalidOperationException("Заявка не найдена.");

                order.CancellationReason = reason;
                order.Status = "отменена";

                await db.SaveChangesAsync();
                await db.Entry(order).ReloadAsync();
            }, $"Отмена заявки: {reason}");

            await LoadOrdersAsync(selected.Id);
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                DbSession.GetErrorMessage(ex),
                "Ошибка отмены заявки",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
        }
    }

    private string? AskCancellationReason(string orderNumber)
    {
        var prompt = new Window
        {
            Title = $"Отмена заявки {orderNumber}",
            Width = 420,
            Height = 230,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            Owner = Window.GetWindow(this),
            ResizeMode = ResizeMode.NoResize,
            Background = (Brush)FindResource("AppBackgroundBrush"),
            FontFamily = new FontFamily("Segoe UI")
        };

        var root = new StackPanel { Margin = new Thickness(16) };
        root.Children.Add(new TextBlock
        {
            Text = "Укажите причину отмены заявки *",
            FontSize = 13,
            FontWeight = FontWeights.SemiBold,
            Margin = new Thickness(0, 0, 0, 8)
        });

        var inputBox = new TextBox
        {
            Height = 76,
            TextWrapping = TextWrapping.Wrap,
            AcceptsReturn = true,
            VerticalContentAlignment = VerticalAlignment.Top,
            Padding = new Thickness(8)
        };
        root.Children.Add(inputBox);

        var buttonsPanel = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            HorizontalAlignment = HorizontalAlignment.Right,
            Margin = new Thickness(0, 14, 0, 0)
        };

        string? result = null;

        var cancelBtn = new Button
        {
            Content = "Назад",
            Style = (Style)FindResource("SecondaryButtonStyle"),
            Margin = new Thickness(0, 0, 8, 0)
        };
        cancelBtn.Click += (_, _) => prompt.Close();

        var confirmBtn = new Button
        {
            Content = "Отменить заявку",
            Style = (Style)FindResource("DangerButtonStyle")
        };
        confirmBtn.Click += (_, _) =>
        {
            if (string.IsNullOrWhiteSpace(inputBox.Text))
            {
                MessageBox.Show("Введите причину отмены.", "Проверка", MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            result = inputBox.Text.Trim();
            prompt.Close();
        };

        buttonsPanel.Children.Add(cancelBtn);
        buttonsPanel.Children.Add(confirmBtn);
        root.Children.Add(buttonsPanel);

        prompt.Content = root;
        prompt.ShowDialog();
        return result;
    }
}