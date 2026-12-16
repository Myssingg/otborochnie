using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using proj.Services;

namespace proj.Views;

public partial class MainWindow : Window
{
    private bool _isLoaded;

    public MainWindow()
    {
        InitializeComponent();
    }

    private void Window_Loaded(object sender, RoutedEventArgs e)
    {
        UserNameTextBlock.Text = UserSession.FullName;
        UserRoleTextBlock.Text = UserSession.GetRoleDisplayName(UserSession.Role);
        _isLoaded = true;
    }

    private async void MainTabControl_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!_isLoaded || !ReferenceEquals(e.Source, MainTabControl))
            return;

        await RefreshActiveTabAsync();
    }

    private async void Window_KeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.F5)
        {
            await RefreshActiveTabAsync();
        }
    }

    private async Task RefreshActiveTabAsync()
    {
        switch (MainTabControl.SelectedIndex)
        {
            case 0:
                await EquipmentTabView.LoadDataAsync();
                break;
            case 1:
                await OrdersTabView.LoadOrdersAsync();
                break;
            case 2:
                await MaterialsTabView.LoadDataAsync();
                break;
        }
    }

    private void LogoutButton_Click(object sender, RoutedEventArgs e)
    {
        UserSession.Clear();
        var loginWindow = new LoginWindow();
        loginWindow.Show();
        Close();
    }
}
