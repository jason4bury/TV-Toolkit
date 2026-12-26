# ---------- settings ----------
$SettingsPath = Join-Path $DataDir 'settings.json'
function Get-DefaultSettings {
    # No TV folder is assumed: the first start opens Settings to ask for one
    return @{ Roots = @(); HoldFolder = ''; RefreshDays = 3
              NewDays = 14; LibView = 'posters'; IgnoreMissing = @()
              MissOwned = $false; MissSpecials = $false; MissContinuing = $false; LibFilter = 0; LibSort = 0
              Theme = 'Dark' }   # Dark (the Test Card look), Light or System (follow Windows)
}
function Import-Settings {
    $s = Get-DefaultSettings
    $j = Read-JsonFile $SettingsPath
    if ($j) { foreach ($p in $j.PSObject.Properties) { if ($s.ContainsKey($p.Name)) { $s[$p.Name] = $p.Value } } }   # unknown/old keys are dropped
    $s.Roots = @($s.Roots | Where-Object { $_ })
    $s.IgnoreMissing = @($s.IgnoreMissing | Where-Object { $_ })
    $TVT.Settings = $s
}
function Save-Settings { Write-JsonFile $SettingsPath $TVT.Settings }
Import-Settings

# ---------- look: the dark "Test Card" theme, or its light version ----------
# Every window's XAML and every colour made in code passes through Convert-ThemeColours, which
# swaps each dark colour for its light partner when the light look is on. The colour bars and
# the yellow TV badge are the same in both. The look is chosen at start, so a change in
# Settings takes effect the next time TV Toolkit starts.
$script:LightColours = @{
    '#101318' = '#F2F4F7'; '#13171D' = '#E7EAEF'; '#171B22' = '#FFFFFF'; '#1F242D' = '#F3F5F8'; '#262C37' = '#E8ECF1'
    '#2C333F' = '#D2D8E0'; '#E9ECF2' = '#1A1F27'; '#98A2B3' = '#596374'; '#C9CFDA' = '#3A4351'; '#35C2D6' = '#0B8497'
    '#1C4F58' = '#CBEDF2'; '#0C1014' = '#FFFFFF'; '#5CC98A' = '#1F8A4C'; '#F0A04B' = '#B4650E'; '#E5566B' = '#C3263F'
    '#232935' = '#E1E6EC'; '#3A4250' = '#B9C1CC'; '#1A1F27' = '#F6F8FA'; '#1A1E25' = '#ECEFF3'; '#16352A' = '#DDF2E5'
    '#2A1C22' = '#FCEBEE'; '#5A2A35' = '#E8B7C0'; '#F3A3B0' = '#A3233A'
}
function Test-LightLook {
    $mode = [string]$TVT.Settings.Theme
    if ($mode -eq 'Light') { return $true }
    if ($mode -eq 'System') {
        try { return ([int](Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction Stop).AppsUseLightTheme -eq 1) } catch { return $false }   # setting not there (older Windows): use the dark look
    }
    return $false
}
$script:LightLook = Test-LightLook
function Convert-ThemeColours([string]$text) {
    if (-not $script:LightLook -or -not $text) { return $text }
    return [regex]::Replace($text, '#[0-9A-Fa-f]{6}\b', { param($m) $k = $m.Value.ToUpperInvariant(); if ($script:LightColours.ContainsKey($k)) { $script:LightColours[$k] } else { $m.Value } })
}

# ---------- window ----------
$ThemeXaml = @'
        <!-- ===== "Test Card" theme ===== -->
        <SolidColorBrush x:Key="Panel" Color="#171B22"/>
        <SolidColorBrush x:Key="Panel2" Color="#1F242D"/>
        <SolidColorBrush x:Key="Panel3" Color="#262C37"/>
        <SolidColorBrush x:Key="Line" Color="#2C333F"/>
        <SolidColorBrush x:Key="Text" Color="#E9ECF2"/>
        <SolidColorBrush x:Key="Sub" Color="#98A2B3"/>
        <SolidColorBrush x:Key="Accent" Color="#35C2D6"/>
        <SolidColorBrush x:Key="AccentDim" Color="#1C4F58"/>
        <SolidColorBrush x:Key="Accent2" Color="#F4C542"/>
        <SolidColorBrush x:Key="Good" Color="#5CC98A"/>
        <SolidColorBrush x:Key="Warn" Color="#F0A04B"/>
        <SolidColorBrush x:Key="Bad" Color="#E5566B"/>

        <Style TargetType="TextBlock"><Setter Property="Foreground" Value="{StaticResource Text}"/></Style>
        <Style TargetType="ToolTip">
            <Setter Property="Background" Value="{StaticResource Panel3}"/><Setter Property="Foreground" Value="{StaticResource Text}"/>
            <Setter Property="BorderBrush" Value="{StaticResource Line}"/><Setter Property="Padding" Value="8,5"/>
        </Style>

        <Style TargetType="Button">
            <Setter Property="Foreground" Value="{StaticResource Text}"/>
            <Setter Property="Background" Value="{StaticResource Panel3}"/>
            <Setter Property="Padding" Value="14,7"/>
            <Setter Property="Margin" Value="0,0,8,0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="B" Background="{TemplateBinding Background}" CornerRadius="4" Padding="{TemplateBinding Padding}" BorderBrush="{StaticResource Line}" BorderThickness="1">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{StaticResource Accent}"/></Trigger>
                            <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="{StaticResource AccentDim}"/></Trigger>
                            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.4"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="AccentButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
            <Setter Property="Background" Value="{StaticResource Accent}"/>
            <Setter Property="Foreground" Value="#0C1014"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
        </Style>
        <Style x:Key="Tile" TargetType="Button">
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Foreground" Value="{StaticResource Text}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="B" Background="Transparent" CornerRadius="6" Padding="4" BorderThickness="2" BorderBrush="Transparent">
                            <ContentPresenter/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{StaticResource Accent}"/><Setter TargetName="B" Property="Background" Value="{StaticResource Panel2}"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="TextBox">
            <Setter Property="Background" Value="{StaticResource Panel2}"/><Setter Property="Foreground" Value="{StaticResource Text}"/>
            <Setter Property="BorderBrush" Value="{StaticResource Line}"/><Setter Property="CaretBrush" Value="{StaticResource Accent}"/>
            <Setter Property="Padding" Value="8,6"/><Setter Property="FontSize" Value="13"/>
            <Setter Property="SelectionBrush" Value="{StaticResource Accent}"/>
        </Style>
        <Style TargetType="PasswordBox">
            <Setter Property="Background" Value="{StaticResource Panel2}"/><Setter Property="Foreground" Value="{StaticResource Text}"/>
            <Setter Property="BorderBrush" Value="{StaticResource Line}"/><Setter Property="CaretBrush" Value="{StaticResource Accent}"/>
            <Setter Property="Padding" Value="8,6"/><Setter Property="FontSize" Value="13"/>
        </Style>
        <Style TargetType="CheckBox">
            <Setter Property="Foreground" Value="{StaticResource Text}"/><Setter Property="Margin" Value="0,0,16,0"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
        </Style>
        <Style TargetType="ProgressBar">
            <Setter Property="Background" Value="{StaticResource Panel3}"/><Setter Property="Foreground" Value="{StaticResource Accent}"/>
            <Setter Property="BorderThickness" Value="0"/>
        </Style>

        <Style TargetType="ComboBoxItem">
            <Setter Property="Foreground" Value="{StaticResource Text}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBoxItem">
                        <Border x:Name="B" Padding="10,6" Background="Transparent"><ContentPresenter/></Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="B" Property="Background" Value="{StaticResource AccentDim}"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="ComboBox">
            <Setter Property="Foreground" Value="{StaticResource Text}"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="MinHeight" Value="32"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <ToggleButton Focusable="False" ClickMode="Press" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton">
                                        <Border x:Name="B" Background="{StaticResource Panel2}" BorderBrush="{StaticResource Line}" BorderThickness="1" CornerRadius="4">
                                            <Path HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,10,0" Data="M0,0 L4,4 L8,0" Stroke="{StaticResource Sub}" StrokeThickness="1.5"/>
                                        </Border>
                                        <ControlTemplate.Triggers>
                                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{StaticResource Accent}"/></Trigger>
                                        </ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <ContentPresenter IsHitTestVisible="False" Margin="10,5,28,5" VerticalAlignment="Center" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
                            <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False">
                                <Border Background="{StaticResource Panel2}" BorderBrush="{StaticResource Line}" BorderThickness="1" MinWidth="{TemplateBinding ActualWidth}" MaxHeight="380" CornerRadius="4">
                                    <ScrollViewer><ItemsPresenter/></ScrollViewer>
                                </Border>
                            </Popup>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="ScrollBar">
            <Setter Property="Width" Value="10"/><Setter Property="MinWidth" Value="10"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                        <Grid Background="Transparent">
                            <Track x:Name="PART_Track" IsDirectionReversed="True">
                                <Track.Thumb><Thumb><Thumb.Template><ControlTemplate><Border CornerRadius="4" Background="#3A4250" Margin="2"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
                            </Track>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="Orientation" Value="Horizontal">
                    <Setter Property="Width" Value="Auto"/><Setter Property="MinWidth" Value="0"/>
                    <Setter Property="Height" Value="10"/><Setter Property="MinHeight" Value="10"/>
                    <Setter Property="Template">
                        <Setter.Value>
                            <ControlTemplate TargetType="ScrollBar">
                                <Grid Background="Transparent">
                                    <Track x:Name="PART_Track" IsDirectionReversed="False">
                                        <Track.Thumb><Thumb><Thumb.Template><ControlTemplate><Border CornerRadius="4" Background="#3A4250" Margin="2"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
                                    </Track>
                                </Grid>
                            </ControlTemplate>
                        </Setter.Value>
                    </Setter>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style TargetType="DataGrid">
            <Setter Property="Background" Value="{StaticResource Panel}"/>
            <Setter Property="Foreground" Value="{StaticResource Text}"/>
            <Setter Property="BorderBrush" Value="{StaticResource Line}"/>
            <Setter Property="RowBackground" Value="{StaticResource Panel}"/>
            <Setter Property="AlternatingRowBackground" Value="#1A1F27"/>
            <Setter Property="HorizontalGridLinesBrush" Value="{StaticResource Line}"/>
            <Setter Property="GridLinesVisibility" Value="Horizontal"/>
            <Setter Property="HeadersVisibility" Value="Column"/>
            <Setter Property="AutoGenerateColumns" Value="False"/>
            <Setter Property="IsReadOnly" Value="True"/>
            <Setter Property="CanUserAddRows" Value="False"/>
            <Setter Property="CanUserDeleteRows" Value="False"/>
            <Setter Property="SelectionMode" Value="Extended"/>
            <Setter Property="RowHeight" Value="30"/>
            <Setter Property="FontSize" Value="13"/>
        </Style>
        <Style TargetType="DataGridColumnHeader">
            <Setter Property="Background" Value="{StaticResource Panel2}"/>
            <Setter Property="Foreground" Value="{StaticResource Sub}"/>
            <Setter Property="Padding" Value="8,7"/>
            <Setter Property="BorderBrush" Value="{StaticResource Line}"/>
            <Setter Property="BorderThickness" Value="0,0,1,1"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
        </Style>
        <Style TargetType="DataGridRow">
            <Style.Triggers>
                <Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="{StaticResource AccentDim}"/></Trigger>
            </Style.Triggers>
        </Style>
        <Style TargetType="DataGridCell">
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="DataGridCell">
                        <Border Background="Transparent" Padding="8,0"><ContentPresenter VerticalAlignment="Center"/></Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="IsSelected" Value="True"><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="Chip" TargetType="ListBoxItem">
            <Setter Property="Foreground" Value="{StaticResource Sub}"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ListBoxItem">
                        <Border x:Name="B" Background="{StaticResource Panel2}" CornerRadius="14" Padding="12,5" Margin="0,0,6,6" BorderBrush="{StaticResource Line}" BorderThickness="1">
                            <ContentPresenter/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{StaticResource Accent}"/></Trigger>
                            <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="{StaticResource Accent}"/><Setter Property="Foreground" Value="#0C1014"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="Nav" TargetType="TabItem">
            <Setter Property="Foreground" Value="{StaticResource Sub}"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TabItem">
                        <Border x:Name="B" Padding="20,11" Background="Transparent" BorderThickness="3,0,0,0" BorderBrush="Transparent">
                            <ContentPresenter ContentSource="Header"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{StaticResource Panel2}"/></Trigger>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="B" Property="Background" Value="{StaticResource Panel2}"/>
                                <Setter TargetName="B" Property="BorderBrush" Value="{StaticResource Accent}"/>
                                <Setter Property="Foreground" Value="{StaticResource Text}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="H1" TargetType="TextBlock"><Setter Property="FontFamily" Value="Bahnschrift SemiBold, Segoe UI"/><Setter Property="FontSize" Value="24"/><Setter Property="Foreground" Value="{StaticResource Text}"/></Style>
        <Style x:Key="H2" TargetType="TextBlock"><Setter Property="FontFamily" Value="Bahnschrift SemiBold, Segoe UI"/><Setter Property="FontSize" Value="16"/><Setter Property="Foreground" Value="{StaticResource Text}"/><Setter Property="Margin" Value="0,0,0,8"/></Style>
        <Style x:Key="Hint" TargetType="TextBlock"><Setter Property="Foreground" Value="{StaticResource Sub}"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="FontSize" Value="12.5"/></Style>
        <Style x:Key="Card" TargetType="Border"><Setter Property="Background" Value="{StaticResource Panel}"/><Setter Property="BorderBrush" Value="{StaticResource Line}"/><Setter Property="BorderThickness" Value="1"/><Setter Property="CornerRadius" Value="6"/><Setter Property="Padding" Value="18"/></Style>
        <Style x:Key="BareText" TargetType="TextBox">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="{StaticResource Text}"/>
            <Setter Property="CaretBrush" Value="{StaticResource Accent}"/>
            <Setter Property="SelectionBrush" Value="{StaticResource Accent}"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <ScrollViewer x:Name="PART_ContentHost" VerticalAlignment="Center" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden"/>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
'@
$MainXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="TV Toolkit" WindowState="Maximized" MinWidth="1100" MinHeight="640" Width="1400" Height="860"
        Background="#101318" Foreground="#E9ECF2" FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
    <Window.Resources>
<!--THEME-->
    </Window.Resources>
    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="5"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- colour bars -->
        <UniformGrid Grid.Row="0" Rows="1">
            <Rectangle Fill="#C9CBCF"/><Rectangle Fill="#F4C542"/><Rectangle Fill="#35C2D6"/><Rectangle Fill="#5CC98A"/>
            <Rectangle Fill="#C55BC9"/><Rectangle Fill="#E5566B"/><Rectangle Fill="#4A79E0"/>
        </UniformGrid>

        <!-- header -->
        <Border Grid.Row="1" Background="#13171D" BorderBrush="{StaticResource Line}" BorderThickness="0,0,0,1" Padding="20,12">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="240"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <Border Background="{StaticResource Accent2}" CornerRadius="5" Padding="7,1" Margin="0,0,9,0">
                        <TextBlock Text="TV" FontFamily="Bahnschrift SemiBold, Segoe UI" FontSize="20" Foreground="#111418"/>
                    </Border>
                    <TextBlock Text="Toolkit" FontFamily="Bahnschrift SemiLight, Segoe UI" FontSize="22" VerticalAlignment="Center"/>
                    <TextBlock x:Name="txtHeaderVersion" Foreground="{StaticResource Sub}" FontSize="12" VerticalAlignment="Bottom" Margin="8,0,0,4"/>
                </StackPanel>
                <Border Grid.Column="1" x:Name="bdSearch" MaxWidth="560" Height="38" HorizontalAlignment="Stretch" Margin="10,0,24,0" VerticalAlignment="Center"
                        Background="{StaticResource Panel2}" BorderBrush="{StaticResource Line}" BorderThickness="1.5" CornerRadius="19" Cursor="IBeam">
                    <Grid>
                        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                        <Canvas Width="16" Height="16" Margin="15,0,10,0" VerticalAlignment="Center" IsHitTestVisible="False">
                            <Ellipse x:Name="elSearchIcon" Width="11.5" Height="11.5" Stroke="{StaticResource Sub}" StrokeThickness="1.8"/>
                            <Line x:Name="lnSearchIcon" X1="10" Y1="10" X2="15.2" Y2="15.2" Stroke="{StaticResource Sub}" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                        </Canvas>
                        <Grid Grid.Column="1">
                            <TextBox x:Name="txtSearch" Style="{StaticResource BareText}" ToolTip="Search show names, channels and genres (Ctrl+F). Esc clears."/>
                            <TextBlock x:Name="txtSearchHint" Text="Search shows, channels, genres..." IsHitTestVisible="False" Foreground="{StaticResource Sub}" FontSize="14" Margin="2,0,0,0" VerticalAlignment="Center"/>
                        </Grid>
                        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center" Margin="6,0,8,0">
                            <TextBlock x:Name="txtSearchCount" Foreground="{StaticResource Sub}" FontSize="12" VerticalAlignment="Center" Margin="0,0,8,0" Visibility="Collapsed"/>
                            <Border x:Name="bdSearchKey" Background="{StaticResource Panel3}" BorderBrush="{StaticResource Line}" BorderThickness="1" CornerRadius="4" Padding="6,1" IsHitTestVisible="False">
                                <TextBlock Text="Ctrl+F" Foreground="{StaticResource Sub}" FontSize="11"/>
                            </Border>
                            <Button x:Name="btnSearchClear" Content="&#x2715;" Visibility="Collapsed" Padding="0" Margin="0" Width="24" Height="24" FontSize="11" ToolTip="Clear search (Esc)" Cursor="Hand">
                                <Button.Template>
                                    <ControlTemplate TargetType="Button">
                                        <Border x:Name="B" Background="{StaticResource Panel3}" CornerRadius="12"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
                                        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{StaticResource AccentDim}"/></Trigger></ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </Button.Template>
                            </Button>
                        </StackPanel>
                    </Grid>
                </Border>
                <StackPanel Grid.Column="2" Orientation="Horizontal">
                    <ItemsControl x:Name="icHeadStats" VerticalAlignment="Center" Margin="0,0,14,0">
                        <ItemsControl.ItemsPanel><ItemsPanelTemplate><StackPanel Orientation="Horizontal"/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                        <ItemsControl.ItemTemplate>
                            <DataTemplate>
                                <Button Tag="{Binding Go}" ToolTip="{Binding Tip}" Cursor="Hand" Margin="0,0,4,0">
                                    <Button.Template>
                                        <ControlTemplate TargetType="Button">
                                            <Border x:Name="B" Background="Transparent" CornerRadius="6" Padding="10,3">
                                                <StackPanel>
                                                    <TextBlock Text="{Binding Value}" Foreground="{Binding Brush}" FontSize="15" FontWeight="SemiBold" HorizontalAlignment="Center"/>
                                                    <TextBlock Text="{Binding Label}" Foreground="{StaticResource Sub}" FontSize="10.5" HorizontalAlignment="Center"/>
                                                </StackPanel>
                                            </Border>
                                            <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{StaticResource Panel3}"/></Trigger></ControlTemplate.Triggers>
                                        </ControlTemplate>
                                    </Button.Template>
                                </Button>
                            </DataTemplate>
                        </ItemsControl.ItemTemplate>
                    </ItemsControl>
                    <Button x:Name="btnScan" ToolTip="Read the TV folders again (F5)" Background="Transparent" Padding="12,4" Margin="0" VerticalAlignment="Center">
                        <StackPanel>
                            <StackPanel Orientation="Horizontal" HorizontalAlignment="Center">
                                <TextBlock Text="&#x21BB;" Foreground="{StaticResource Accent}" FontWeight="SemiBold" Margin="0,0,6,0"/>
                                <TextBlock Text="Rescan" FontWeight="SemiBold"/>
                            </StackPanel>
                            <TextBlock x:Name="txtLastScan" FontSize="10" Foreground="{StaticResource Sub}" HorizontalAlignment="Center"/>
                        </StackPanel>
                    </Button>
                </StackPanel>
            </Grid>
        </Border>

        <TabControl x:Name="tabMain" Grid.Row="2" BorderThickness="0" Background="Transparent" Padding="0">
            <TabControl.Template>
                <ControlTemplate TargetType="TabControl">
                    <Grid>
                        <Grid.ColumnDefinitions><ColumnDefinition Width="200"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                        <Border Background="{StaticResource Panel}" BorderBrush="{StaticResource Line}" BorderThickness="0,0,1,0">
                            <StackPanel IsItemsHost="True" Margin="0,14,0,0"/>
                        </Border>
                        <ContentPresenter Grid.Column="1" ContentSource="SelectedContent"/>
                    </Grid>
                </ControlTemplate>
            </TabControl.Template>

            <!-- ================= LIBRARY ================= -->
            <TabItem Header="Library" Style="{StaticResource Nav}" x:Name="tLibrary">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <Grid Margin="20,16,10,0">
                        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
                        <StackPanel Orientation="Horizontal" Margin="4,0,0,10">
                            <TextBlock Text="Show" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,8,0"/>
                            <ComboBox x:Name="cmbLibFilter" Width="200" Margin="0,0,16,0"/>
                            <TextBlock Text="Sort" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,8,0"/>
                            <ComboBox x:Name="cmbLibSort" Width="180" Margin="0,0,16,0"/>
                            <TextBlock x:Name="txtLibCount" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,16,0"/>
                            <Button x:Name="btnViewPosters" Content="&#x25A6;  Posters" Padding="12,5" Margin="0,0,4,0" ToolTip="Show the library as a poster wall"/>
                            <Button x:Name="btnViewList" Content="&#x2630;  List" Padding="12,5" Margin="0" ToolTip="Show the library as a sortable list"/>
                        </StackPanel>
                        <DataGrid Grid.Row="1" x:Name="dgLibList" Visibility="Collapsed" SelectionMode="Single" IsReadOnly="True" CanUserSortColumns="True" RowHeight="40" Margin="4,0,0,10">
                            <DataGrid.Columns>
                                <DataGridTemplateColumn Header="" Width="34" CanUserSort="False">
                                    <DataGridTemplateColumn.CellTemplate><DataTemplate><Image Source="{Binding Poster}" Width="24" Height="36" Stretch="UniformToFill"/></DataTemplate></DataGridTemplateColumn.CellTemplate>
                                </DataGridTemplateColumn>
                                <DataGridTextColumn Header="Show" Binding="{Binding Title}" SortMemberPath="SortName" Width="3*"/>
                                <DataGridTextColumn Header="Channel" Binding="{Binding Channel}" SortMemberPath="Channel" Width="1.4*"/>
                                <DataGridTextColumn Header="Status" Binding="{Binding Status}" SortMemberPath="Status" Width="100"/>
                                <DataGridTextColumn Header="Seasons" Binding="{Binding SeasonsN}" SortMemberPath="SeasonsN" Width="80"/>
                                <DataGridTextColumn Header="Latest season" Binding="{Binding DoneText}" SortMemberPath="DoneText" Width="110"/>
                                <DataGridTextColumn Header="Episodes" Binding="{Binding Eps}" SortMemberPath="Eps" Width="84"/>
                                <DataGridTextColumn Header="Size" Binding="{Binding SizeText}" SortMemberPath="Size" Width="90"/>
                                <DataGridTextColumn Header="Quality" Binding="{Binding Quality}" SortMemberPath="Quality" Width="80"/>
                                <DataGridTextColumn Header="Newest episode" Binding="{Binding NewestText}" SortMemberPath="Newest" Width="120"/>
                                <DataGridTextColumn Header="New" Binding="{Binding NewText}" SortMemberPath="NewCount" Width="60"/>
                                <DataGridTextColumn Header="Next airing" Binding="{Binding NextText}" SortMemberPath="Next" Width="120"/>
                            </DataGrid.Columns>
                        </DataGrid>
                        <ScrollViewer Grid.Row="1" x:Name="svShows" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                            <Grid>
                                <ItemsControl x:Name="icShows">
                                    <ItemsControl.ItemsPanel><ItemsPanelTemplate><WrapPanel/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                                    <ItemsControl.ItemTemplate>
                                        <DataTemplate>
                                            <Button Tag="{Binding Folder}" Style="{StaticResource Tile}" Margin="4,4,4,10" Width="158" ToolTip="{Binding Tip}">
                                                <StackPanel>
                                                    <Grid Width="146" Height="215">
                                                        <Border Background="#232935" CornerRadius="4">
                                                            <TextBlock Text="{Binding Title}" TextWrapping="Wrap" Foreground="{StaticResource Sub}" FontSize="15" Margin="12" VerticalAlignment="Center" TextAlignment="Center" FontFamily="Bahnschrift, Segoe UI"/>
                                                        </Border>
                                                        <Image Source="{Binding Poster}" Stretch="UniformToFill"/>
                                                        <Border VerticalAlignment="Bottom" HorizontalAlignment="Right" Width="24" Height="24" CornerRadius="12" Margin="6" Background="#5CC98B" BorderBrush="#101318" BorderThickness="2" Visibility="{Binding DoneVis}" ToolTip="{Binding DoneTip}">
                                                            <TextBlock Text="&#x2713;" Foreground="#111418" FontWeight="Bold" FontSize="12" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                                        </Border>
                                                        <Border VerticalAlignment="Top" HorizontalAlignment="Right" Background="{Binding BadgeBrush}" CornerRadius="3" Margin="6" Padding="6,2" Visibility="{Binding BadgeVis}">
                                                            <TextBlock Text="{Binding Badge}" Foreground="#111418" FontSize="10.5" FontWeight="Bold"/>
                                                        </Border>
                                                    </Grid>
                                                    <TextBlock Text="{Binding Title}" FontWeight="SemiBold" Margin="2,7,2,0" TextTrimming="CharacterEllipsis"/>
                                                    <TextBlock Text="{Binding Sub}" Foreground="{StaticResource Sub}" FontSize="11.5" Margin="2,2,2,0" TextTrimming="CharacterEllipsis"/>
                                                </StackPanel>
                                            </Button>
                                        </DataTemplate>
                                    </ItemsControl.ItemTemplate>
                                </ItemsControl>
                                <StackPanel x:Name="spEmpty" VerticalAlignment="Center" HorizontalAlignment="Center" Margin="0,120,0,0" Visibility="Collapsed">
                                    <TextBlock Text="No shows yet" Style="{StaticResource H1}" HorizontalAlignment="Center"/>
                                    <TextBlock x:Name="txtEmpty" Style="{StaticResource Hint}" TextAlignment="Center" Margin="0,8,0,0" MaxWidth="420" Text="Check your TV folder in Settings, then press Rescan library."/>
                                </StackPanel>
                            </Grid>
                        </ScrollViewer>
                    </Grid>

                    <!-- detail panel -->
                    <Border Grid.Column="1" x:Name="bdDetail" Width="740" Background="{StaticResource Panel}" BorderBrush="{StaticResource Line}" BorderThickness="1,0,0,0" Visibility="Collapsed">
                        <Grid Margin="20,16,20,14">
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>
                            <Image x:Name="imgBackdrop" Grid.RowSpan="3" Margin="-20,-16,-20,0" Height="330" VerticalAlignment="Top" Stretch="UniformToFill" Opacity="0.30" IsHitTestVisible="False">
                                <Image.OpacityMask>
                                    <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                                        <GradientStop Color="#FF000000" Offset="0"/>
                                        <GradientStop Color="#99000000" Offset="0.55"/>
                                        <GradientStop Color="#00000000" Offset="1"/>
                                    </LinearGradientBrush>
                                </Image.OpacityMask>
                            </Image>
                            <Grid>
                                <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                                <Border Width="120" Height="177" Background="#232935" CornerRadius="4" VerticalAlignment="Top">
                                    <Image x:Name="imgDetail" Stretch="UniformToFill"/>
                                </Border>
                                <StackPanel Grid.Column="1" Margin="16,0,8,0">
                                    <TextBlock x:Name="txtDetailTitle" Style="{StaticResource H1}" TextWrapping="Wrap"/>
                                    <TextBlock x:Name="txtDetailMeta" Foreground="{StaticResource Sub}" Margin="0,4,0,0" TextWrapping="Wrap"/>
                                    <TextBlock x:Name="txtDetailNext" Foreground="{StaticResource Accent2}" Margin="0,4,0,0" TextWrapping="Wrap"/>
                                    <ScrollViewer MaxHeight="88" VerticalScrollBarVisibility="Auto" Margin="0,8,0,0">
                                        <TextBlock x:Name="txtDetailOverview" TextWrapping="Wrap" Foreground="#C9CFDA" LineHeight="19"/>
                                    </ScrollViewer>
                                </StackPanel>
                                <Button Grid.Column="2" x:Name="btnCloseDetail" Content="&#x2715;" Padding="9,4" Margin="0" VerticalAlignment="Top" ToolTip="Close"/>
                            </Grid>
                            <WrapPanel Grid.Row="1" Margin="0,12,0,0">
                                <Button x:Name="btnShowFolder" Content="Open folder" Margin="0,0,6,6"/>
                                <Button x:Name="btnShowConfirm" Content="&#x2714;  Confirm match" Style="{StaticResource AccentButton}" Margin="0,0,6,6" ToolTip="This best guess is right - stop flagging it" Visibility="Collapsed"/>
                                <Button x:Name="btnShowMatch" Content="Fix match..." Margin="0,0,6,6" ToolTip="Choose which show this folder is"/>
                                <Button x:Name="btnShowRefresh" Content="Refresh info" Margin="0,0,6,6"/>
                            </WrapPanel>
                            <StackPanel Grid.Row="2" Margin="0,4,0,0">
                                <TextBlock x:Name="txtCastHead" Text="Cast" Style="{StaticResource H2}" Margin="0,2,0,6"/>
                                <ScrollViewer x:Name="svCast" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                                    <ItemsControl x:Name="icCast">
                                        <ItemsControl.ItemsPanel><ItemsPanelTemplate><StackPanel Orientation="Horizontal"/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                                        <ItemsControl.ItemTemplate>
                                            <DataTemplate>
                                                <Button Tag="{Binding Key}" Style="{StaticResource Tile}" Margin="0,0,2,4" ToolTip="{Binding Tip}">
                                                <StackPanel Width="84">
                                                    <Grid Width="64" Height="64">
                                                        <Grid.Clip><EllipseGeometry Center="32,32" RadiusX="32" RadiusY="32"/></Grid.Clip>
                                                        <Ellipse Fill="#262C37"/>
                                                        <TextBlock Text="{Binding Initials}" Foreground="{StaticResource Sub}" HorizontalAlignment="Center" VerticalAlignment="Center" FontSize="16"/>
                                                        <Image Source="{Binding Photo}" Stretch="Uniform" Width="64" VerticalAlignment="Top" Margin="0,-2,0,0"/>
                                                        <Ellipse Stroke="{StaticResource Line}" StrokeThickness="1.5"/>
                                                    </Grid>
                                                    <TextBlock Text="{Binding Name}" FontSize="11.5" TextAlignment="Center" TextTrimming="CharacterEllipsis" Margin="0,4,0,0"/>
                                                    <TextBlock Text="{Binding Role}" FontSize="10.5" Foreground="{StaticResource Sub}" TextAlignment="Center" TextTrimming="CharacterEllipsis"/>
                                                </StackPanel>
                                                </Button>
                                            </DataTemplate>
                                        </ItemsControl.ItemTemplate>
                                    </ItemsControl>
                                </ScrollViewer>
                                <ListBox x:Name="lbSeasons" Background="Transparent" BorderThickness="0" Margin="0,8,0,4" ItemContainerStyle="{StaticResource Chip}" DisplayMemberPath="Label" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
                                    <ListBox.ItemsPanel><ItemsPanelTemplate><WrapPanel/></ItemsPanelTemplate></ListBox.ItemsPanel>
                                </ListBox>
                            </StackPanel>
                            <DataGrid Grid.Row="3" x:Name="dgEpisodes" RowHeight="50">
                                <DataGrid.RowStyle>
                                    <Style TargetType="DataGridRow">
                                        <Style.Triggers>
                                            <DataTrigger Binding="{Binding IsNew}" Value="True"><Setter Property="Background" Value="#16352A"/><Setter Property="FontWeight" Value="SemiBold"/></DataTrigger>
                                            <Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="{StaticResource AccentDim}"/></Trigger>
                                        </Style.Triggers>
                                    </Style>
                                </DataGrid.RowStyle>
                                <DataGrid.Columns>
                                    <DataGridTemplateColumn Header="" Width="44">
                                        <DataGridTemplateColumn.CellTemplate>
                                            <DataTemplate>
                                                <Border Background="{Binding MarkBg}" CornerRadius="3" Padding="5,1" HorizontalAlignment="Left">
                                                    <TextBlock Text="{Binding Mark}" Foreground="{Binding MarkFg}" FontSize="10.5" FontWeight="Bold"/>
                                                </Border>
                                            </DataTemplate>
                                        </DataGridTemplateColumn.CellTemplate>
                                    </DataGridTemplateColumn>
                                    <DataGridTemplateColumn Header="" Width="84" CanUserSort="False">
                                        <DataGridTemplateColumn.CellTemplate>
                                            <DataTemplate>
                                                <Grid Width="76" Height="43" Margin="0,2">
                                                    <Border Background="#232935" CornerRadius="3"/>
                                                    <Image Source="{Binding Thumb}" Stretch="UniformToFill"><Image.Clip><RectangleGeometry Rect="0,0,76,43" RadiusX="3" RadiusY="3"/></Image.Clip></Image>
                                                </Grid>
                                            </DataTemplate>
                                        </DataGridTemplateColumn.CellTemplate>
                                    </DataGridTemplateColumn>
                                    <DataGridTextColumn Header="Ep" Binding="{Binding Ep}" Width="54"/>
                                    <DataGridTextColumn Header="Title" Binding="{Binding Title}" Width="*"/>
                                    <DataGridTextColumn Header="Aired" Binding="{Binding Aired}" Width="92"/>
                                    <DataGridTextColumn Header="State" Binding="{Binding State}" Width="72"/>
                                    <DataGridTextColumn Header="Quality" Binding="{Binding Res}" Width="62"/>
                                    <DataGridTextColumn Header="Size" Binding="{Binding SizeText}" Width="74"/>
                                </DataGrid.Columns>
                            </DataGrid>
                            <TextBlock Grid.Row="4" x:Name="txtEpOverview" Style="{StaticResource Hint}" Margin="0,8,0,0" MaxHeight="60"/>
                            <WrapPanel Grid.Row="5" Margin="0,10,0,0">
                                <Button x:Name="btnEpPlay" Content="&#x25B6;  Play" Style="{StaticResource AccentButton}" Margin="0,0,6,6"/>
                                <Button x:Name="btnEpOpen" Content="Show file" Margin="0,0,6,6"/>
                            </WrapPanel>
                        </Grid>
                    </Border>
                </Grid>
            </TabItem>

            <!-- ================= NEW ================= -->
            <TabItem Header="New" Style="{StaticResource Nav}" x:Name="tNew">
                <Grid Margin="24,18">
                    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                    <StackPanel>
                        <TextBlock Text="New episodes" Style="{StaticResource H1}"/>
                        <TextBlock x:Name="txtNewHint" Style="{StaticResource Hint}" Margin="0,4,0,14"/>
                    </StackPanel>
                    <WrapPanel Grid.Row="1" Margin="0,0,0,12">
                        <TextBlock Text="Show" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,8,6"/>
                        <ComboBox x:Name="cmbNewRange" Width="200" Margin="0,0,16,6"/>
                        <TextBlock x:Name="txtNewSummary" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,0,6"/>
                    </WrapPanel>
                    <DataGrid Grid.Row="2" x:Name="dgNew" RowHeight="58">
                        <DataGrid.Columns>
                            <DataGridTemplateColumn Header="" Width="98" CanUserSort="False">
                                <DataGridTemplateColumn.CellTemplate>
                                    <DataTemplate>
                                        <Grid Width="88" Height="50" Margin="0,2">
                                            <Border Background="#232935" CornerRadius="3"/>
                                            <Image Source="{Binding Thumb}" Stretch="UniformToFill"><Image.Clip><RectangleGeometry Rect="0,0,88,50" RadiusX="3" RadiusY="3"/></Image.Clip></Image>
                                        </Grid>
                                    </DataTemplate>
                                </DataGridTemplateColumn.CellTemplate>
                            </DataGridTemplateColumn>

                            <DataGridTextColumn Header="Added" Binding="{Binding AddedText}" Width="110"/>
                            <DataGridTextColumn Header="Show" Binding="{Binding Show}" Width="2*"/>
                            <DataGridTextColumn Header="Ep" Binding="{Binding Ep}" Width="70"/>
                            <DataGridTextColumn Header="Title" Binding="{Binding Title}" Width="2*"/>
                            <DataGridTextColumn Header="Res" Binding="{Binding Res}" Width="64"/>
                            <DataGridTextColumn Header="Size" Binding="{Binding SizeText}" Width="84"/>
                        </DataGrid.Columns>
                    </DataGrid>
                    <WrapPanel Grid.Row="3" Margin="0,12,0,0">
                        <Button x:Name="btnNewPlay" Content="&#x25B6;  Play" Style="{StaticResource AccentButton}"/>
                        <Button x:Name="btnNewDismiss" Content="Not new" ToolTip="Take the selected episodes off this list"/>
                        <Button x:Name="btnNewGo" Content="Go to show"/>
                        <Button x:Name="btnNewOpen" Content="Show file"/>
                    </WrapPanel>
                </Grid>
            </TabItem>

            <!-- ================= CALENDAR ================= -->
            <TabItem Header="Calendar" Style="{StaticResource Nav}" x:Name="tCalendar">
                <Grid Margin="20,16,20,14">
                    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
                    <DockPanel>
                        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                            <Button x:Name="btnCalPrev" Content="&#x25C0;  Previous week"/>
                            <Button x:Name="btnCalToday" Content="This week"/>
                            <Button x:Name="btnCalNext" Content="Next week  &#x25B6;"/>
                            <Button x:Name="btnCalIcs" Content="Save to my calendar (.ics)" Margin="8,0,0,0" ToolTip="Save the next 3 months of your shows' episodes as a calendar file for Outlook, Google Calendar or your phone"/>
                            <Button x:Name="btnCalRefresh" Content="Refresh airing info" Style="{StaticResource AccentButton}" Margin="8,0,0,0"/>
                        </StackPanel>
                        <StackPanel>
                            <TextBlock Text="Calendar" Style="{StaticResource H1}"/>
                            <TextBlock x:Name="txtCalRange" Foreground="{StaticResource Accent2}" FontSize="14" Margin="0,4,0,0"/>
                        </StackPanel>
                    </DockPanel>
                    <WrapPanel Grid.Row="1" Margin="0,12,0,4">
                        <CheckBox x:Name="chkCalHideHave" Content="Hide episodes already on disk" Margin="0,0,16,6"/>
                        <TextBlock x:Name="txtCalSummary" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,0,6"/>
                    </WrapPanel>
                    <Border Grid.Row="2" x:Name="bdCalMissed" Background="#2A1C22" BorderBrush="#5A2A35" BorderThickness="1" CornerRadius="6" Padding="12,8" Margin="0,4,0,10" Visibility="Collapsed">
                        <DockPanel>
                            <TextBlock DockPanel.Dock="Left" x:Name="txtCalMissed" Foreground="#F3A3B0" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,12,0"/>
                            <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                                <ItemsControl x:Name="icCalMissed">
                                    <ItemsControl.ItemsPanel><ItemsPanelTemplate><StackPanel Orientation="Horizontal"/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                                    <ItemsControl.ItemTemplate>
                                        <DataTemplate>
                                            <Button Tag="{Binding Folder}" Content="{Binding Label}" ToolTip="{Binding Tip}" Padding="10,4" Margin="0,0,6,0" FontSize="12"/>
                                        </DataTemplate>
                                    </ItemsControl.ItemTemplate>
                                </ItemsControl>
                            </ScrollViewer>
                        </DockPanel>
                    </Border>
                    <ItemsControl Grid.Row="3" x:Name="icCalendar">
                        <ItemsControl.ItemsPanel><ItemsPanelTemplate><UniformGrid Rows="1"/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                        <ItemsControl.ItemTemplate>
                            <DataTemplate>
                                <Border Margin="0,0,8,0" Background="{StaticResource Panel}" BorderBrush="{Binding BorderBrush}" BorderThickness="{Binding BorderWidth}" CornerRadius="6">
                                    <DockPanel>
                                        <Border DockPanel.Dock="Top" Background="{Binding HeadBg}" CornerRadius="5,5,0,0" Padding="10,8">
                                            <DockPanel>
                                                <Border DockPanel.Dock="Right" Background="{Binding CountBg}" CornerRadius="9" Padding="7,1" VerticalAlignment="Center" Visibility="{Binding CountVis}">
                                                    <TextBlock Text="{Binding Count}" FontSize="11" FontWeight="Bold" Foreground="{Binding HeadBg}"/>
                                                </Border>
                                                <StackPanel>
                                                    <TextBlock Text="{Binding DayName}" FontFamily="Bahnschrift SemiBold, Segoe UI" FontSize="15" Foreground="{Binding HeadFg}"/>
                                                    <TextBlock Text="{Binding DateText}" FontSize="12" Foreground="{Binding HeadSub}"/>
                                                </StackPanel>
                                            </DockPanel>
                                        </Border>
                                        <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                                            <StackPanel Margin="6,8,6,6">
                                                <ItemsControl ItemsSource="{Binding Episodes}">
                                                    <ItemsControl.ItemTemplate>
                                                        <DataTemplate>
                                                            <Button Tag="{Binding Folder}" Style="{StaticResource Tile}" Margin="0,0,0,4" ToolTip="{Binding Tip}">
                                                                <Grid>
                                                                    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                                                                    <Grid Width="46" Height="68" VerticalAlignment="Top">
                                                                        <Border Background="#232935" CornerRadius="3"/>
                                                                        <Image Source="{Binding Poster}" Stretch="UniformToFill"/>
                                                                    </Grid>
                                                                    <StackPanel Grid.Column="1" Margin="8,0,0,0">
                                                                        <TextBlock Text="{Binding Show}" FontWeight="SemiBold" FontSize="12.5" TextTrimming="CharacterEllipsis"/>
                                                                        <TextBlock Text="{Binding EpLine}" FontSize="11.5" Foreground="#C9CFDA" TextTrimming="CharacterEllipsis" Margin="0,1,0,0"/>
                                                                        <TextBlock Text="{Binding TimeLine}" FontSize="11" Foreground="{StaticResource Sub}" TextTrimming="CharacterEllipsis" Margin="0,1,0,0"/>
                                                                        <Border Background="{Binding StatusBg}" CornerRadius="3" Padding="5,1" HorizontalAlignment="Left" Margin="0,4,0,0">
                                                                            <TextBlock Text="{Binding Status}" FontSize="10" FontWeight="Bold" Foreground="#111418"/>
                                                                        </Border>
                                                                    </StackPanel>
                                                                </Grid>
                                                            </Button>
                                                        </DataTemplate>
                                                    </ItemsControl.ItemTemplate>
                                                </ItemsControl>
                                                <TextBlock Text="{Binding EmptyText}" Foreground="{StaticResource Sub}" FontSize="12" Margin="4,6,4,0" TextWrapping="Wrap"/>
                                            </StackPanel>
                                        </ScrollViewer>
                                    </DockPanel>
                                </Border>
                            </DataTemplate>
                        </ItemsControl.ItemTemplate>
                    </ItemsControl>
                </Grid>
            </TabItem>

            <!-- ================= CAST ================= -->
            <TabItem Header="Cast" Style="{StaticResource Nav}" x:Name="tCast">
                <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                    <Grid Margin="20,16,10,0">
                        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
                        <WrapPanel Margin="4,0,0,10">
                            <Grid Width="240" Margin="0,0,8,6">
                                <TextBox x:Name="txtCastSearch"/>
                                <TextBlock x:Name="txtCastSearchHint" Text="Search cast or character..." IsHitTestVisible="False" Foreground="{StaticResource Sub}" Margin="11,0,0,0" VerticalAlignment="Center"/>
                            </Grid>
                            <Button x:Name="btnClearCastSearch" Content="Clear" Margin="0,0,16,6" ToolTip="Empty the cast search (Esc)"/>
                            <TextBlock Text="Show" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,8,6"/>
                            <ComboBox x:Name="cmbCastFilter" Width="220" Margin="0,0,16,6"/>
                            <TextBlock Text="Sort" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,8,6"/>
                            <ComboBox x:Name="cmbCastSort" Width="190" Margin="0,0,16,6"/>
                            <TextBlock x:Name="txtCastCount" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,0,6"/>
                        </WrapPanel>
                        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                            <Grid>
                                <ItemsControl x:Name="icPeople">
                                    <ItemsControl.ItemsPanel><ItemsPanelTemplate><WrapPanel/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                                    <ItemsControl.ItemTemplate>
                                        <DataTemplate>
                                            <Button Tag="{Binding Key}" Style="{StaticResource Tile}" Margin="2,2,2,8" Width="122" ToolTip="{Binding Tip}">
                                                <StackPanel>
                                                    <Grid Width="92" Height="92">
                                                        <Grid.Clip><EllipseGeometry Center="46,46" RadiusX="46" RadiusY="46"/></Grid.Clip>
                                                        <Ellipse Fill="#262C37"/>
                                                        <TextBlock Text="{Binding Initials}" Foreground="{StaticResource Sub}" HorizontalAlignment="Center" VerticalAlignment="Center" FontSize="22"/>
                                                        <Image Source="{Binding Photo}" Stretch="Uniform" Width="92" VerticalAlignment="Top" Margin="0,-3,0,0"/>
                                                        <Ellipse Stroke="{StaticResource Line}" StrokeThickness="1.5"/>
                                                    </Grid>
                                                    <TextBlock Text="{Binding Name}" FontWeight="SemiBold" TextAlignment="Center" TextTrimming="CharacterEllipsis" Margin="2,7,2,0"/>
                                                    <TextBlock Text="{Binding Sub}" Foreground="{StaticResource Sub}" FontSize="11.5" TextAlignment="Center" TextTrimming="CharacterEllipsis" Margin="2,2,2,0"/>
                                                </StackPanel>
                                            </Button>
                                        </DataTemplate>
                                    </ItemsControl.ItemTemplate>
                                </ItemsControl>
                                <TextBlock x:Name="txtCastEmpty" Style="{StaticResource Hint}" HorizontalAlignment="Center" Margin="0,120,0,0" TextAlignment="Center" MaxWidth="440" Visibility="Collapsed"/>
                            </Grid>
                        </ScrollViewer>
                    </Grid>

                    <Border Grid.Column="1" x:Name="bdPerson" Width="640" Background="{StaticResource Panel}" BorderBrush="{StaticResource Line}" BorderThickness="1,0,0,0" Visibility="Collapsed">
                        <Grid Margin="22,18,22,14">
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>
                            <Grid>
                                <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                                <Grid Width="150" Height="150" VerticalAlignment="Top">
                                    <Grid.Clip><EllipseGeometry Center="75,75" RadiusX="75" RadiusY="75"/></Grid.Clip>
                                    <Ellipse Fill="#262C37"/>
                                    <TextBlock x:Name="txtPersonInitials" Foreground="{StaticResource Sub}" HorizontalAlignment="Center" VerticalAlignment="Center" FontSize="36"/>
                                    <Image x:Name="imgPerson" Stretch="Uniform" Width="150" VerticalAlignment="Top" Margin="0,-4,0,0"/>
                                    <Ellipse Stroke="{StaticResource Accent2}" StrokeThickness="2"/>
                                </Grid>
                                <StackPanel Grid.Column="1" Margin="20,8,8,0" VerticalAlignment="Center">
                                    <TextBlock x:Name="txtPersonName" Style="{StaticResource H1}" FontSize="28" TextWrapping="Wrap"/>
                                    <TextBlock x:Name="txtPersonMeta" Foreground="{StaticResource Sub}" Margin="0,6,0,0" TextWrapping="Wrap" FontSize="13.5"/>
                                    <TextBlock x:Name="txtPersonMeta2" Foreground="{StaticResource Sub}" Margin="0,3,0,0" TextWrapping="Wrap"/>
                                    <TextBlock x:Name="txtPersonSummary" Foreground="{StaticResource Accent2}" Margin="0,8,0,0" TextWrapping="Wrap"/>
                                </StackPanel>
                                <Button Grid.Column="2" x:Name="btnClosePerson" Content="&#x2715;" Padding="9,4" Margin="0" VerticalAlignment="Top" ToolTip="Close"/>
                            </Grid>
                            <StackPanel Grid.Row="1" Margin="0,14,0,0">
                                <WrapPanel>
                                    <Button x:Name="btnPersonBack" Content="Back to show" Style="{StaticResource AccentButton}" Margin="0,0,6,6" Visibility="Collapsed"/>
                                    <Button x:Name="btnPersonTvmaze" Content="Open on TVmaze" Margin="0,0,6,6"/>
                                    <Button x:Name="btnPersonRefresh" Content="Refresh" Margin="0,0,6,6"/>
                                </WrapPanel>
                                <Border x:Name="bdPersonBio" Background="{StaticResource Panel2}" BorderBrush="{StaticResource Line}" BorderThickness="1" CornerRadius="6" Padding="14,10" Margin="0,6,0,0" Visibility="Collapsed">
                                    <StackPanel>
                                        <DockPanel Margin="0,0,0,6">
                                            <Button x:Name="btnPersonBioMore" DockPanel.Dock="Right" Content="Show more" Padding="10,3" Margin="0" FontSize="12"/>
                                            <TextBlock Text="Biography" Style="{StaticResource H2}" Margin="0" VerticalAlignment="Center"/>
                                        </DockPanel>
                                        <ScrollViewer x:Name="svPersonBio" MaxHeight="96" VerticalScrollBarVisibility="Disabled">
                                            <TextBlock x:Name="txtPersonBio" TextWrapping="Wrap" Foreground="#C9CFDA" LineHeight="20" FontSize="13"/>
                                        </ScrollViewer>
                                        <TextBlock Text="Biography from TVmaze" Foreground="{StaticResource Sub}" FontSize="10.5" Margin="0,6,0,0"/>
                                    </StackPanel>
                                </Border>
                            </StackPanel>
                            <TextBlock Grid.Row="2" x:Name="txtPersonLibHead" Text="In your library" Style="{StaticResource H2}" Margin="0,10,0,8"/>
                            <ScrollViewer Grid.Row="3" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                                <ItemsControl x:Name="icPersonShows">
                                    <ItemsControl.ItemsPanel><ItemsPanelTemplate><StackPanel Orientation="Horizontal"/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                                    <ItemsControl.ItemTemplate>
                                        <DataTemplate>
                                            <Button Tag="{Binding Folder}" Style="{StaticResource Tile}" Margin="0,0,4,6" Width="112" ToolTip="{Binding Tip}">
                                                <StackPanel>
                                                    <Grid Width="100" Height="148">
                                                        <Border Background="#232935" CornerRadius="4">
                                                            <TextBlock Text="{Binding Title}" TextWrapping="Wrap" Foreground="{StaticResource Sub}" Margin="8" VerticalAlignment="Center" TextAlignment="Center"/>
                                                        </Border>
                                                        <Image Source="{Binding Poster}" Stretch="UniformToFill"/>
                                                    </Grid>
                                                    <TextBlock Text="{Binding Title}" FontWeight="SemiBold" FontSize="12" Margin="2,6,2,0" TextTrimming="CharacterEllipsis"/>
                                                    <TextBlock Text="{Binding Role}" Foreground="{StaticResource Sub}" FontSize="11" Margin="2,1,2,0" TextTrimming="CharacterEllipsis"/>
                                                </StackPanel>
                                            </Button>
                                        </DataTemplate>
                                    </ItemsControl.ItemTemplate>
                                </ItemsControl>
                            </ScrollViewer>
                            <TextBlock Grid.Row="4" x:Name="txtOtherHead" Text="Other TV" Style="{StaticResource H2}" Margin="0,16,0,8"/>
                            <DataGrid Grid.Row="5" x:Name="dgCredits" SelectionMode="Single" ToolTip="Double-click to open the show on TVmaze">
                                <DataGrid.Columns>
                                    <DataGridTextColumn Header="Show" Binding="{Binding Show}" Width="2*"/>
                                    <DataGridTextColumn Header="As" Binding="{Binding Character}" Width="2*"/>
                                    <DataGridTextColumn Header="Years" Binding="{Binding Years}" Width="84"/>
                                    <DataGridTextColumn Header="Network" Binding="{Binding Network}" Width="*"/>
                                </DataGrid.Columns>
                            </DataGrid>
                        </Grid>
                    </Border>
                </Grid>
            </TabItem>

            <!-- ================= MISSING ================= -->
            <TabItem Header="Missing episodes" Style="{StaticResource Nav}" x:Name="tMissing">
                <Grid Margin="24,18">
                    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                    <StackPanel>
                        <TextBlock Text="Missing episodes" Style="{StaticResource H1}"/>
                        <TextBlock Style="{StaticResource Hint}" Margin="0,4,0,14" Text="Episodes that have aired (according to TVmaze) but aren't on disk. The check runs when you first open this page; press Check now to run it again."/>
                    </StackPanel>
                    <WrapPanel Grid.Row="1" Margin="0,0,0,12">
                        <Button x:Name="btnMissRun" Content="Check now" Style="{StaticResource AccentButton}" Margin="0,0,16,6"/>
                        <CheckBox x:Name="chkMissOwned" Content="Only seasons I have some of" Margin="0,0,16,6"/>
                        <CheckBox x:Name="chkMissSpecials" Content="Include specials" Margin="0,0,16,6"/>
                        <CheckBox x:Name="chkMissContinuing" Content="Continuing shows only" Margin="0,0,16,6"/>
                        <Grid Width="220" Margin="0,0,8,6">
                            <TextBox x:Name="txtMissFilter"/>
                            <TextBlock x:Name="txtMissFilterHint" Text="Filter by show..." IsHitTestVisible="False" Foreground="{StaticResource Sub}" Margin="11,0,0,0" VerticalAlignment="Center"/>
                        </Grid>
                        <Button x:Name="btnClearMissFilter" Content="Clear" Margin="0,0,10,6" ToolTip="Empty the show filter (Esc)"/>
                        <TextBlock x:Name="txtMissSummary" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,0,6"/>
                    </WrapPanel>
                    <DataGrid Grid.Row="2" x:Name="dgMissing">
                        <DataGrid.Columns>
                            <DataGridTextColumn Header="Show" Binding="{Binding Show}" Width="2*"/>
                            <DataGridTextColumn Header="Ep" Binding="{Binding Ep}" Width="70"/>
                            <DataGridTextColumn Header="Title" Binding="{Binding Title}" Width="2*"/>
                            <DataGridTextColumn Header="Aired" Binding="{Binding Aired}" Width="100"/>
                        </DataGrid.Columns>
                    </DataGrid>
                    <WrapPanel Grid.Row="3" Margin="0,12,0,0">
                        <Button x:Name="btnMissGo" Content="Go to show"/>
                        <Button x:Name="btnMissIgnore" Content="Ignore this show" ToolTip="Leave this show out of future missing-episode checks"/>
                        <Button x:Name="btnMissExport" Content="Export list..."/>
                    </WrapPanel>
                </Grid>
            </TabItem>

            <!-- ================= FILENAMES ================= -->
            <TabItem Header="Filename checker" Style="{StaticResource Nav}">
                <Grid Margin="24,18">
                    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                    <StackPanel>
                        <TextBlock Text="Filename checker" Style="{StaticResource H1}"/>
                        <TextBlock Style="{StaticResource Hint}" Margin="0,4,0,14" Text="Finds files that don't follow 'Show - 1x01 - Title', have the wrong title, or sit in the wrong season folder. Nothing is renamed until you select rows and press Rename. Subtitles and other files with the same name are renamed with the video."/>
                    </StackPanel>
                    <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,12">
                        <Button x:Name="btnNamesRun" Content="Check names" Style="{StaticResource AccentButton}" Margin="0,0,16,0"/>
                        <CheckBox x:Name="chkNamesTitles" Content="Compare titles with TVmaze" IsChecked="True"/>
                        <CheckBox x:Name="chkNamesHideFormat" Content="Hide formatting-only differences"/>
                        <TextBlock x:Name="txtNamesSummary" Foreground="{StaticResource Sub}" VerticalAlignment="Center"/>
                    </StackPanel>
                    <DataGrid Grid.Row="2" x:Name="dgNames">
                        <DataGrid.Columns>
                            <DataGridTextColumn Header="Show" Binding="{Binding Show}" Width="170"/>
                            <DataGridTextColumn Header="Problem" Binding="{Binding Issue}" Width="210"/>
                            <DataGridTextColumn Header="Current name" Binding="{Binding Current}" Width="*"/>
                            <DataGridTextColumn Header="Rename to" Binding="{Binding Proposed}" Width="*"/>
                        </DataGrid.Columns>
                    </DataGrid>
                    <WrapPanel Grid.Row="3" Margin="0,12,0,0">
                        <Button x:Name="btnNamesApply" Content="Rename selected" Style="{StaticResource AccentButton}"/>
                        <Button x:Name="btnNamesUndo" Content="Undo last rename batch"/>
                        <Button x:Name="btnNamesOpen" Content="Show file"/>
                    </WrapPanel>
                </Grid>
            </TabItem>

            <!-- ================= DUPLICATES ================= -->
            <TabItem Header="Duplicates &amp; quality" Style="{StaticResource Nav}" x:Name="tDupes">
                <Grid Margin="24,18">
                    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
                    <StackPanel>
                        <TextBlock Text="Duplicates" Style="{StaticResource H1}"/>
                        <TextBlock x:Name="txtDupes" Style="{StaticResource Hint}" Margin="0,4,0,12" Text="Episodes that have more than one file. Biggest copy first. Resolution is read from the video files."/>
                    </StackPanel>
                    <DataGrid Grid.Row="1" x:Name="dgDupes">
                        <DataGrid.Columns>
                            <DataGridTextColumn Header="Show" Binding="{Binding Show}" Width="180"/>
                            <DataGridTextColumn Header="Ep" Binding="{Binding Ep}" Width="70"/>
                            <DataGridTextColumn Header="File" Binding="{Binding File}" Width="*"/>
                            <DataGridTextColumn Header="Size" Binding="{Binding SizeText}" Width="90"/>
                            <DataGridTextColumn Header="Res" Binding="{Binding Res}" Width="70"/>
                            <DataGridTextColumn Header="Folder" Binding="{Binding Folder}" Width="80"/>
                        </DataGrid.Columns>
                    </DataGrid>
                    <WrapPanel Grid.Row="2" Margin="0,10,0,0">
                        <Button x:Name="btnDupesPlay" Content="&#x25B6;  Play"/>
                        <Button x:Name="btnDupesOpen" Content="Show file"/>
                        <Button x:Name="btnDupesMove" Content="Move to holding folder..." ToolTip="Moves the selected files (and their subtitles) out of the library into the holding folder set in Settings"/>
                    </WrapPanel>
                    <TextBlock Grid.Row="3" Text="Quality by show" Style="{StaticResource H2}" Margin="0,20,0,8"/>
                    <DataGrid Grid.Row="4" x:Name="dgQuality">
                        <DataGrid.Columns>
                            <DataGridTextColumn Header="Show" Binding="{Binding Show}" Width="*"/>
                            <DataGridTextColumn Header="Episodes" Binding="{Binding Episodes}" Width="80"/>
                            <DataGridTextColumn Header="Files" Binding="{Binding Files}" Width="70"/>
                            <DataGridTextColumn Header="Size" Binding="{Binding SizeText}" Width="90"/>
                            <DataGridTextColumn Header="2160p" Binding="{Binding UHD}" Width="70"/>
                            <DataGridTextColumn Header="1080p" Binding="{Binding FHD}" Width="70"/>
                            <DataGridTextColumn Header="720p" Binding="{Binding HD}" Width="70"/>
                            <DataGridTextColumn Header="SD" Binding="{Binding SD}" Width="60"/>
                            <DataGridTextColumn Header="Unknown" Binding="{Binding Unknown}" Width="80"/>
                        </DataGrid.Columns>
                    </DataGrid>
                </Grid>
            </TabItem>

            <!-- ================= PROBLEM FILES ================= -->
            <TabItem Header="Problem files" Style="{StaticResource Nav}" x:Name="tProblems">
                <Grid Margin="24,18">
                    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                    <StackPanel>
                        <TextBlock Text="Problem files" Style="{StaticResource H1}"/>
                        <TextBlock Style="{StaticResource Hint}" Margin="0,4,0,14" Text="Things in your show folders that look wrong: tiny or unreadable episodes, unfinished downloads, episodes not in a season folder, junk files, subtitles or .nfo files with no episode, and empty folders. Nothing changes until you choose an action, and files are moved to the holding folder rather than deleted."/>
                    </StackPanel>
                    <WrapPanel Grid.Row="1" Margin="0,0,0,12">
                        <Button x:Name="btnProbRun" Content="Check now" Style="{StaticResource AccentButton}" Margin="0,0,16,6"/>
                        <TextBlock Text="Show" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,8,6"/>
                        <ComboBox x:Name="cmbProbType" Width="300" Margin="0,0,16,6"/>
                        <TextBlock x:Name="txtProbSummary" Foreground="{StaticResource Sub}" VerticalAlignment="Center" Margin="0,0,0,6"/>
                    </WrapPanel>
                    <DataGrid Grid.Row="2" x:Name="dgProblems">
                        <DataGrid.Columns>
                            <DataGridTextColumn Header="Problem" Binding="{Binding Type}" Width="260"/>
                            <DataGridTextColumn Header="Show" Binding="{Binding Show}" Width="200"/>
                            <DataGridTextColumn Header="File or folder" Binding="{Binding File}" Width="*"/>
                            <DataGridTextColumn Header="Details" Binding="{Binding Detail}" Width="140"/>
                        </DataGrid.Columns>
                    </DataGrid>
                    <WrapPanel Grid.Row="3" Margin="0,12,0,0">
                        <Button x:Name="btnProbHold" Content="Move to holding folder" Style="{StaticResource AccentButton}" ToolTip="Move the selected files (and their subtitles) out of the library"/>
                        <Button x:Name="btnProbSeason" Content="Move into season folder" ToolTip="Move selected 'Not in a season folder' episodes into the right S01, S02... folder"/>
                        <Button x:Name="btnProbEmpty" Content="Remove empty folders" ToolTip="Remove the selected folders if they are still empty"/>
                        <Button x:Name="btnProbOpen" Content="Show file"/>
                        <Button x:Name="btnProbPlay" Content="&#x25B6;  Play"/>
                    </WrapPanel>
                </Grid>
            </TabItem>

            <!-- ================= STATS ================= -->
            <TabItem Header="Stats" Style="{StaticResource Nav}" x:Name="tStats">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <StackPanel Margin="24,18,10,140">
                        <DockPanel Margin="0,0,14,14">
                            <Button DockPanel.Dock="Right" x:Name="btnStatsRefresh" Content="Refresh" VerticalAlignment="Center" Margin="0"/>
                            <StackPanel>
                                <TextBlock Text="Stats" Style="{StaticResource H1}"/>
                                <TextBlock x:Name="txtStatsWhen" Style="{StaticResource Hint}" Margin="0,4,0,0"/>
                            </StackPanel>
                        </DockPanel>
                        <ItemsControl x:Name="icStatTiles" Margin="0,0,0,4">
                            <ItemsControl.ItemsPanel><ItemsPanelTemplate><WrapPanel/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                            <ItemsControl.ItemTemplate>
                                <DataTemplate>
                                    <Border Style="{StaticResource Card}" Width="232" Margin="0,0,14,14" Padding="18,14" ToolTip="{Binding Tip}">
                                        <StackPanel>
                                            <TextBlock Text="{Binding Label}" Foreground="{StaticResource Sub}" FontSize="12.5"/>
                                            <TextBlock Text="{Binding Value}" FontFamily="Bahnschrift SemiBold, Segoe UI" FontSize="30" Foreground="{Binding ValueBrush}" Margin="0,2,0,0"/>
                                            <TextBlock Text="{Binding Sub}" Foreground="{StaticResource Sub}" FontSize="11.5" TextWrapping="Wrap"/>
                                            <Grid Height="6" Margin="0,8,0,0" Visibility="{Binding BarVis}">
                                                <Grid.ColumnDefinitions><ColumnDefinition Width="{Binding BarUsed}"/><ColumnDefinition Width="{Binding BarFree}"/></Grid.ColumnDefinitions>
                                                <Border Grid.ColumnSpan="2" Background="{StaticResource Panel3}" CornerRadius="3"/>
                                                <Border Background="{Binding BarBrush}" CornerRadius="3"/>
                                            </Grid>
                                        </StackPanel>
                                    </Border>
                                </DataTemplate>
                            </ItemsControl.ItemTemplate>
                        </ItemsControl>
                        <Grid>
                            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                            <Border Style="{StaticResource Card}" Margin="0,0,14,14" Grid.Row="0" Grid.Column="0">
                                <StackPanel>
                                    <TextBlock Text="Episodes added" Style="{StaticResource H2}"/>
                                    <TextBlock x:Name="icStatAddedSub" Style="{StaticResource Hint}" Margin="0,-4,0,12"/>
                                    <ItemsControl x:Name="icStatAdded" Height="176">
                                        <ItemsControl.ItemsPanel><ItemsPanelTemplate><UniformGrid Rows="1"/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                                        <ItemsControl.ItemTemplate>
                                            <DataTemplate>
                                                <Grid Margin="3,0" ToolTip="{Binding Tip}" Background="Transparent">
                                                    <Grid.RowDefinitions><RowDefinition Height="18"/><RowDefinition Height="*"/><RowDefinition Height="22"/></Grid.RowDefinitions>
                                                    <TextBlock Text="{Binding Top}" Foreground="{StaticResource Text}" FontSize="11" TextAlignment="Center" VerticalAlignment="Bottom"/>
                                                    <Border Grid.Row="1" BorderBrush="{StaticResource Line}" BorderThickness="0,0,0,1">
                                                        <Border Background="{Binding BarBrush}" CornerRadius="4,4,0,0" VerticalAlignment="Bottom" MaxWidth="34">
                                                            <Border.Height><Binding Path="BarHeight"/></Border.Height>
                                                        </Border>
                                                    </Border>
                                                    <TextBlock Grid.Row="2" Text="{Binding Label}" Foreground="{StaticResource Sub}" FontSize="11" TextAlignment="Center" VerticalAlignment="Bottom"/>
                                                </Grid>
                                            </DataTemplate>
                                        </ItemsControl.ItemTemplate>
                                    </ItemsControl>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Card}" Margin="0,0,14,14" Grid.Row="1" Grid.Column="0">
                                <StackPanel>
                                    <TextBlock Text="Channels" Style="{StaticResource H2}"/>
                                    <TextBlock Text="Number of your shows on each channel" Style="{StaticResource Hint}" Margin="0,-4,0,12"/>
                                    <ItemsControl x:Name="icStatNetworks">
                                        <ItemsControl.ItemTemplate>
                                            <DataTemplate>
                                                <Grid Margin="0,0,0,7" ToolTip="{Binding Tip}" Background="Transparent">
                                                    <Grid.ColumnDefinitions><ColumnDefinition Width="5*" MinWidth="170"/><ColumnDefinition Width="4*"/><ColumnDefinition Width="80"/></Grid.ColumnDefinitions>
                                                    <TextBlock Text="{Binding Label}" TextTrimming="CharacterEllipsis" VerticalAlignment="Center" Margin="0,0,10,0"/>
                                                    <Border Grid.Column="1" Background="{StaticResource Panel3}" CornerRadius="0,4,4,0" Height="12" VerticalAlignment="Center"/>
                                                    <Grid Grid.Column="1">
                                                        <Grid.ColumnDefinitions><ColumnDefinition Width="{Binding BarStar}"/><ColumnDefinition Width="{Binding RestStar}"/></Grid.ColumnDefinitions>
                                                        <Border Background="{StaticResource Accent}" CornerRadius="0,4,4,0" Height="12" VerticalAlignment="Center"/>
                                                    </Grid>
                                                    <TextBlock Grid.Column="2" Text="{Binding ValueText}" Foreground="{StaticResource Sub}" TextAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                            </DataTemplate>
                                        </ItemsControl.ItemTemplate>
                                    </ItemsControl>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Card}" Margin="0,0,14,14" Grid.Row="1" Grid.Column="1">
                                <StackPanel>
                                    <TextBlock Text="Genres" Style="{StaticResource H2}"/>
                                    <TextBlock Text="Number of your shows in each genre (a show can have several)" Style="{StaticResource Hint}" Margin="0,-4,0,12"/>
                                    <ItemsControl x:Name="icStatGenres">
                                        <ItemsControl.ItemTemplate>
                                            <DataTemplate>
                                                <Grid Margin="0,0,0,7" ToolTip="{Binding Tip}" Background="Transparent">
                                                    <Grid.ColumnDefinitions><ColumnDefinition Width="5*" MinWidth="170"/><ColumnDefinition Width="4*"/><ColumnDefinition Width="80"/></Grid.ColumnDefinitions>
                                                    <TextBlock Text="{Binding Label}" TextTrimming="CharacterEllipsis" VerticalAlignment="Center" Margin="0,0,10,0"/>
                                                    <Border Grid.Column="1" Background="{StaticResource Panel3}" CornerRadius="0,4,4,0" Height="12" VerticalAlignment="Center"/>
                                                    <Grid Grid.Column="1">
                                                        <Grid.ColumnDefinitions><ColumnDefinition Width="{Binding BarStar}"/><ColumnDefinition Width="{Binding RestStar}"/></Grid.ColumnDefinitions>
                                                        <Border Background="{StaticResource Accent}" CornerRadius="0,4,4,0" Height="12" VerticalAlignment="Center"/>
                                                    </Grid>
                                                    <TextBlock Grid.Column="2" Text="{Binding ValueText}" Foreground="{StaticResource Sub}" TextAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                            </DataTemplate>
                                        </ItemsControl.ItemTemplate>
                                    </ItemsControl>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Card}" Margin="0,0,14,14" Grid.Row="2" Grid.Column="0">
                                <StackPanel>
                                    <TextBlock Text="Biggest shows" Style="{StaticResource H2}"/>
                                    <TextBlock Text="Space used on your TV drive" Style="{StaticResource Hint}" Margin="0,-4,0,12"/>
                                    <ItemsControl x:Name="icStatBiggest">
                                        <ItemsControl.ItemTemplate>
                                            <DataTemplate>
                                                <Grid Margin="0,0,0,7" ToolTip="{Binding Tip}" Background="Transparent">
                                                    <Grid.ColumnDefinitions><ColumnDefinition Width="5*" MinWidth="170"/><ColumnDefinition Width="4*"/><ColumnDefinition Width="80"/></Grid.ColumnDefinitions>
                                                    <TextBlock Text="{Binding Label}" TextTrimming="CharacterEllipsis" VerticalAlignment="Center" Margin="0,0,10,0"/>
                                                    <Border Grid.Column="1" Background="{StaticResource Panel3}" CornerRadius="0,4,4,0" Height="12" VerticalAlignment="Center"/>
                                                    <Grid Grid.Column="1">
                                                        <Grid.ColumnDefinitions><ColumnDefinition Width="{Binding BarStar}"/><ColumnDefinition Width="{Binding RestStar}"/></Grid.ColumnDefinitions>
                                                        <Border Background="{StaticResource Accent}" CornerRadius="0,4,4,0" Height="12" VerticalAlignment="Center"/>
                                                    </Grid>
                                                    <TextBlock Grid.Column="2" Text="{Binding ValueText}" Foreground="{StaticResource Sub}" TextAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                            </DataTemplate>
                                        </ItemsControl.ItemTemplate>
                                    </ItemsControl>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Card}" Margin="0,0,14,14" Grid.Row="2" Grid.Column="1">
                                <StackPanel>
                                    <TextBlock Text="Most episodes" Style="{StaticResource H2}"/>
                                    <TextBlock Text="Episodes on disk" Style="{StaticResource Hint}" Margin="0,-4,0,12"/>
                                    <ItemsControl x:Name="icStatMostEps">
                                        <ItemsControl.ItemTemplate>
                                            <DataTemplate>
                                                <Grid Margin="0,0,0,7" ToolTip="{Binding Tip}" Background="Transparent">
                                                    <Grid.ColumnDefinitions><ColumnDefinition Width="5*" MinWidth="170"/><ColumnDefinition Width="4*"/><ColumnDefinition Width="80"/></Grid.ColumnDefinitions>
                                                    <TextBlock Text="{Binding Label}" TextTrimming="CharacterEllipsis" VerticalAlignment="Center" Margin="0,0,10,0"/>
                                                    <Border Grid.Column="1" Background="{StaticResource Panel3}" CornerRadius="0,4,4,0" Height="12" VerticalAlignment="Center"/>
                                                    <Grid Grid.Column="1">
                                                        <Grid.ColumnDefinitions><ColumnDefinition Width="{Binding BarStar}"/><ColumnDefinition Width="{Binding RestStar}"/></Grid.ColumnDefinitions>
                                                        <Border Background="{StaticResource Accent}" CornerRadius="0,4,4,0" Height="12" VerticalAlignment="Center"/>
                                                    </Grid>
                                                    <TextBlock Grid.Column="2" Text="{Binding ValueText}" Foreground="{StaticResource Sub}" TextAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                            </DataTemplate>
                                        </ItemsControl.ItemTemplate>
                                    </ItemsControl>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Card}" Margin="0,0,14,14" Grid.Row="0" Grid.Column="1">
                                <StackPanel>
                                    <TextBlock Text="Picture quality" Style="{StaticResource H2}"/>
                                    <TextBlock x:Name="txtStatResSub" Text="Episode files by resolution" Style="{StaticResource Hint}" Margin="0,-4,0,12"/>
                                    <ItemsControl x:Name="icStatRes">
                                        <ItemsControl.ItemTemplate>
                                            <DataTemplate>
                                                <Grid Margin="0,0,0,7" ToolTip="{Binding Tip}" Background="Transparent">
                                                    <Grid.ColumnDefinitions><ColumnDefinition Width="5*" MinWidth="170"/><ColumnDefinition Width="4*"/><ColumnDefinition Width="80"/></Grid.ColumnDefinitions>
                                                    <TextBlock Text="{Binding Label}" TextTrimming="CharacterEllipsis" VerticalAlignment="Center" Margin="0,0,10,0"/>
                                                    <Border Grid.Column="1" Background="{StaticResource Panel3}" CornerRadius="0,4,4,0" Height="12" VerticalAlignment="Center"/>
                                                    <Grid Grid.Column="1">
                                                        <Grid.ColumnDefinitions><ColumnDefinition Width="{Binding BarStar}"/><ColumnDefinition Width="{Binding RestStar}"/></Grid.ColumnDefinitions>
                                                        <Border Background="{StaticResource Accent}" CornerRadius="0,4,4,0" Height="12" VerticalAlignment="Center"/>
                                                    </Grid>
                                                    <TextBlock Grid.Column="2" Text="{Binding ValueText}" Foreground="{StaticResource Sub}" TextAlignment="Right" VerticalAlignment="Center"/>
                                                </Grid>
                                            </DataTemplate>
                                        </ItemsControl.ItemTemplate>
                                    </ItemsControl>
                                </StackPanel>
                            </Border>
                        </Grid>
                    </StackPanel>
                </ScrollViewer>
            </TabItem>

            <!-- ================= UTILITIES ================= -->
            <TabItem Header="Utilities" Style="{StaticResource Nav}" x:Name="tUtils">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <StackPanel Margin="24,18" MaxWidth="900" HorizontalAlignment="Left">
                        <TextBlock Text="Utilities" Style="{StaticResource H1}" Margin="0,0,0,16"/>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="Backups" Style="{StaticResource H2}"/>
                                <TextBlock Style="{StaticResource Hint}" Margin="0,0,0,12" Text="A backup holds your settings and show matches (not the image cache). The last 15 are kept in the Backups folder (Open data folder, below). A backup is also made automatically before any restore."/>
                                <WrapPanel>
                                    <Button x:Name="btnBackup" Content="Back up now" Style="{StaticResource AccentButton}"/>
                                    <Button x:Name="btnRestore" Content="Restore from backup..."/>
                                    <TextBlock x:Name="txtBackupInfo" Foreground="{StaticResource Sub}" VerticalAlignment="Center"/>
                                </WrapPanel>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="Move settings between PCs" Style="{StaticResource H2}"/>
                                <TextBlock Style="{StaticResource Hint}" Margin="0,0,0,12" Text="Export a single file with your settings and show matches, then import it on the other PC. Your library is rescanned there."/>
                                <WrapPanel>
                                    <Button x:Name="btnExportSettings" Content="Export settings..."/>
                                    <Button x:Name="btnImportSettings" Content="Import settings..."/>
                                </WrapPanel>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="Printable show list" Style="{StaticResource H2}"/>
                                <TextBlock Style="{StaticResource Hint}" Margin="0,0,0,12" Text="Makes a clean page listing every show with its seasons, episode count, status and size, and opens it in your browser ready to print."/>
                                <WrapPanel>
                                    <Button x:Name="btnPrintList" Content="Make printable list" Style="{StaticResource AccentButton}"/>
                                    <CheckBox x:Name="chkPrintEps" Content="Include episode numbers"/>
                                </WrapPanel>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource Card}">
                            <StackPanel>
                                <TextBlock Text="Housekeeping" Style="{StaticResource H2}"/>
                                <WrapPanel>
                                    <Button x:Name="btnOpenData" Content="Open data folder" ToolTip="Settings, show matches, cache, logs and backups (%APPDATA%\TV Toolkit)"/>
                                    <Button x:Name="btnRematchAll" Content="Re-match unmatched shows"/>
                                    <Button x:Name="btnRefreshAll" Content="Refresh all show info"/>
                                    <Button x:Name="btnReadMedia" Content="Re-read video details" ToolTip="Read resolution and length from every episode file again"/>
                                    <Button x:Name="btnClearImages" Content="Clear image cache"/>
                                </WrapPanel>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                </ScrollViewer>
            </TabItem>

            <!-- ================= SETTINGS ================= -->
            <TabItem Header="Settings" Style="{StaticResource Nav}" x:Name="tSettings">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <StackPanel Margin="24,18" MaxWidth="900" HorizontalAlignment="Left">
                        <TextBlock Text="Settings" Style="{StaticResource H1}" Margin="0,0,0,16"/>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="TV folders" Style="{StaticResource H2}"/>
                                <TextBlock Style="{StaticResource Hint}" Margin="0,0,0,8" Text="One per line. Each folder inside is treated as a show (Show\S01\Show - 1x01 - Title.mkv)."/>
                                <TextBox x:Name="txtRoots" AcceptsReturn="True" Height="70" VerticalScrollBarVisibility="Auto"/>
                                <TextBlock Style="{StaticResource Hint}" Margin="0,12,0,6" Text="Holding folder for duplicates you move out of the library (it's skipped when scanning):"/>
                                <TextBox x:Name="txtHold"/>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="Show information" Style="{StaticResource H2}"/>
                                <TextBlock Style="{StaticResource Hint}" Margin="0,0,0,10" Text="Posters, cast, episode lists and air dates come from TVmaze. It's free and needs no API key."/>
                                <StackPanel Orientation="Horizontal">
                                    <TextBlock Text="Refresh every (days)" VerticalAlignment="Center" Margin="0,0,10,0"/>
                                    <TextBox x:Name="txtRefreshDays" Width="60"/>
                                    <TextBlock Style="{StaticResource Hint}" VerticalAlignment="Center" Margin="10,0,0,0" Text="for continuing shows (ended shows: every 30 days)"/>
                                </StackPanel>
                                <WrapPanel Margin="0,10,0,0"><Button x:Name="btnTestMaze" Content="Test TVmaze"/><TextBlock x:Name="txtMazeTest" Foreground="{StaticResource Sub}" VerticalAlignment="Center"/></WrapPanel>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="New episodes" Style="{StaticResource H2}"/>
                                <StackPanel Orientation="Horizontal">
                                    <TextBlock Text="Count episodes as new for" VerticalAlignment="Center" Margin="0,0,10,0"/>
                                    <TextBox x:Name="txtNewDays" Width="60"/>
                                    <TextBlock Style="{StaticResource Hint}" VerticalAlignment="Center" Margin="10,0,0,0" Text="days after they arrive on the drive"/>
                                </StackPanel>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="Look" Style="{StaticResource H2}"/>
                                <StackPanel Orientation="Horizontal">
                                    <RadioButton x:Name="rbThemeDark" GroupName="Theme" Content="Dark (Test Card)" Foreground="{StaticResource Text}" Margin="0,0,18,0"/>
                                    <RadioButton x:Name="rbThemeLight" GroupName="Theme" Content="Light" Foreground="{StaticResource Text}" Margin="0,0,18,0"/>
                                    <RadioButton x:Name="rbThemeSystem" GroupName="Theme" Content="Follow Windows" Foreground="{StaticResource Text}"/>
                                </StackPanel>
                                <TextBlock Style="{StaticResource Hint}" Margin="0,8,0,0" Text="A new look is used the next time TV Toolkit starts."/>
                            </StackPanel>
                        </Border>
                        <WrapPanel>
                            <Button x:Name="btnSaveSettings" Content="Save settings" Style="{StaticResource AccentButton}"/>
                            <TextBlock x:Name="txtSettingsSaved" Foreground="{StaticResource Good}" VerticalAlignment="Center"/>
                        </WrapPanel>
                    </StackPanel>
                </ScrollViewer>
            </TabItem>

            <!-- ================= HELP ================= -->
            <TabItem Header="Help" Style="{StaticResource Nav}" x:Name="tHelp">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <StackPanel Margin="24,18" MaxWidth="900" HorizontalAlignment="Left">
                        <TextBlock Text="Help" Style="{StaticResource H1}" Margin="0,0,0,6"/>
                        <TextBlock Style="{StaticResource Hint}" FontSize="13.5" Margin="0,0,0,16" Text="TV Toolkit reads your TV folders, matches each show with TVmaze and keeps an eye on what you have. It never renames, moves or deletes anything without asking, and files you move out go to a holding folder rather than being deleted."/>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="Getting started" Style="{StaticResource H2}"/>
                                <TextBlock TextWrapping="Wrap" LineHeight="21" Text="1.  Settings: put in your TV folders, one per line. Each folder inside is a show (Show\S01\Show - 1x01 - Title.mkv). Season folders can be S01, Season 1 or Specials.&#x0a;2.  Save settings, then scan (F5). The first scan matches every show with TVmaze, which takes a minute or two.&#x0a;3.  A show marked NO MATCH or CHECK MATCH needs its match checking: open it and choose Confirm match if it's right, or Fix match... to pick the show (Clear empties its search box)."/>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="Library" Style="{StaticResource H2}"/>
                                <TextBlock TextWrapping="Wrap" LineHeight="21" Text="A poster wall or a sortable list. Badges show new episodes, episodes airing this week, ended shows and matches to check; a green tick means you have every aired episode of the latest season. Click a show for its overview, cast, seasons and episode list.&#x0a;Search by name, channel, genre, status or year with Ctrl+F (Esc clears), or type a letter to jump to shows starting with it."/>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="Keeping up" Style="{StaticResource H2}"/>
                                <TextBlock TextWrapping="Wrap" LineHeight="21" Text="New: episodes that arrived on the drive recently, newest first.&#x0a;Calendar: the week ahead with UK air times and channels, and anything that aired in the last 7 days that you don't have. Save the next 3 months as an .ics file for Outlook, Google Calendar or your phone.&#x0a;Missing episodes: aired episodes that aren't on disk, with options for specials, owned seasons only and continuing shows only. Filter by show narrows the list; Clear (or Esc) empties it."/>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="Tidying up" Style="{StaticResource H2}"/>
                                <TextBlock TextWrapping="Wrap" LineHeight="21" Text="Filename checker: files that don't follow Show - 1x01 - Title, have the wrong title or sit in the wrong season folder. Preview, rename (subtitles, .nfo files and artwork go with the video) and undo.&#x0a;Duplicates &amp; quality: more than one file for the same episode, and picture quality per show. Move the copies you don't want to the holding folder (set it in Settings).&#x0a;Problem files: tiny or unreadable episodes, unfinished downloads, samples, episodes outside a season folder, junk and orphan files, and empty folders."/>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="Everything else" Style="{StaticResource H2}"/>
                                <TextBlock TextWrapping="Wrap" LineHeight="21" Text="Cast: everyone in your shows, with photos, biographies and their other TV work. Search cast or character narrows it; Clear (or Esc) empties it.&#x0a;Stats: shows, episodes, space used, viewing time, free space per drive and charts.&#x0a;Utilities: backup and restore, moving settings to another PC, a printable show list, refreshing all show info and clearing the picture cache.&#x0a;Settings > Look: the dark Test Card look, a light version, or follow Windows."/>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource Card}" Margin="0,0,0,14">
                            <StackPanel>
                                <TextBlock Text="Keys" Style="{StaticResource H2}"/>
                                <TextBlock TextWrapping="Wrap" LineHeight="21" Text="F5  rescan the library     Ctrl+F  search     Esc  clear the search     F1  this page"/>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                </ScrollViewer>
            </TabItem>

            <!-- ================= ABOUT ================= -->
            <TabItem Header="About" Style="{StaticResource Nav}">
                <Grid Margin="24,18,24,14">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="*" MaxWidth="820"/><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel>
                        <StackPanel Orientation="Horizontal">
                            <Border Background="{StaticResource Accent2}" CornerRadius="6" Padding="10,2" Margin="0,0,12,0">
                                <TextBlock Text="TV" FontFamily="Bahnschrift SemiBold, Segoe UI" FontSize="30" Foreground="#111418"/>
                            </Border>
                            <StackPanel VerticalAlignment="Center">
                                <TextBlock Text="TV Toolkit" Style="{StaticResource H1}"/>
                                <TextBlock x:Name="txtAboutVersion" Foreground="{StaticResource Sub}"/>
                            </StackPanel>
                        </StackPanel>
                        <TextBlock Style="{StaticResource Hint}" FontSize="13.5" Margin="0,18,0,0" Text="A desktop companion for the TV programmes on your NAS. Browse your shows as a poster wall or a list, with info, cast, backdrops and episode pictures from TVmaze. See what has arrived and what is airing, save the schedule to your calendar, find missing episodes and problem files, tidy up file names and duplicates, and keep an eye on drive space."/>
                        <Border Style="{StaticResource Card}" Margin="0,22,0,0">
                            <StackPanel>
                                <TextBlock Text="Credits" Style="{StaticResource H2}"/>
                                <Grid Margin="0,4,0,0">
                                    <Grid.ColumnDefinitions><ColumnDefinition Width="190"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                                    <Grid.RowDefinitions><RowDefinition/><RowDefinition/><RowDefinition/><RowDefinition/><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
                                    <TextBlock Grid.Row="0" Text="Made by" Foreground="{StaticResource Sub}" Margin="0,0,0,10"/>
                                    <TextBlock Grid.Row="0" Grid.Column="1" TextWrapping="Wrap" Margin="0,0,0,10">Jason Rhodes, built with Claude (Anthropic)</TextBlock>
                                    <TextBlock Grid.Row="1" Text="Show information" Foreground="{StaticResource Sub}" Margin="0,0,0,10"/>
                                    <TextBlock Grid.Row="1" Grid.Column="1" TextWrapping="Wrap" Margin="0,0,0,10"><Hyperlink NavigateUri="https://www.tvmaze.com" Foreground="{StaticResource Accent}">TVmaze</Hyperlink> - show details, episode lists, air times, posters, cast, photos and biographies. TVmaze data is licensed under <Hyperlink NavigateUri="https://creativecommons.org/licenses/by-sa/4.0/" Foreground="{StaticResource Accent}">CC BY-SA 4.0</Hyperlink>.</TextBlock>
                                    <TextBlock Grid.Row="2" Text="Built with" Foreground="{StaticResource Sub}" Margin="0,0,0,10"/>
                                    <TextBlock Grid.Row="2" Grid.Column="1" TextWrapping="Wrap" Margin="0,0,0,10">Windows PowerShell and WPF (.NET). Fonts: Bahnschrift and Segoe UI from Microsoft Windows.</TextBlock>
                                    <TextBlock Grid.Row="3" Text="Images" Foreground="{StaticResource Sub}" Margin="0,0,0,10"/>
                                    <TextBlock Grid.Row="3" Grid.Column="1" TextWrapping="Wrap" Margin="0,0,0,10">Posters and photos remain the property of their respective owners and are shown for personal use.</TextBlock>
                                    <TextBlock Grid.Row="5" Text="Source and licence" Foreground="{StaticResource Sub}" Margin="0,10,0,0"/>
                                    <TextBlock Grid.Row="5" Grid.Column="1" TextWrapping="Wrap" Margin="0,10,0,0"><Hyperlink NavigateUri="https://github.com/jason4bury/TV-Toolkit" Foreground="{StaticResource Accent}">github.com/jason4bury/TV-Toolkit</Hyperlink> - free and open source under the MIT licence. TV Toolkit isn't affiliated with or endorsed by TVmaze.</TextBlock>
                                    <TextBlock Grid.Row="4" Text="Look" Foreground="{StaticResource Sub}"/>
                                    <TextBlock Grid.Row="4" Grid.Column="1" TextWrapping="Wrap">"Test Card" theme - colour bars, slate and cyan.</TextBlock>
                                </Grid>
                            </StackPanel>
                        </Border>
                        <TextBlock Text="Data" Style="{StaticResource H2}" Margin="0,22,0,8"/>
                        <TextBlock x:Name="txtAboutData" Style="{StaticResource Hint}" FontSize="13"/>
                        </StackPanel>
                    </ScrollViewer>
                    <Border Grid.Column="2" Style="{StaticResource Card}" Padding="0">
                        <DockPanel>
                            <TextBlock DockPanel.Dock="Top" Text="What's new" Style="{StaticResource H2}" Margin="18,16,18,8"/>
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <TextBlock x:Name="txtAboutNew" Style="{StaticResource Hint}" FontSize="13" LineHeight="21" Margin="18,0,18,16"/>
                            </ScrollViewer>
                        </DockPanel>
                    </Border>
                </Grid>
            </TabItem>
        </TabControl>

        <!-- 'since you last opened it' card -->
        <Border Grid.Row="2" x:Name="bdSince" Visibility="Collapsed" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,28,24" Width="400"
                Background="{StaticResource Panel2}" BorderBrush="{StaticResource Accent}" BorderThickness="1" CornerRadius="8" Padding="18,14">
            <Border.Effect><DropShadowEffect BlurRadius="24" ShadowDepth="4" Opacity="0.55"/></Border.Effect>
            <StackPanel>
                <DockPanel>
                    <Button x:Name="btnSinceClose" DockPanel.Dock="Right" Content="&#x2715;" Padding="8,2" Margin="8,0,0,0" ToolTip="Close"/>
                    <StackPanel>
                        <TextBlock Text="Since you last opened TV Toolkit" FontWeight="SemiBold" FontSize="15"/>
                        <TextBlock x:Name="txtSinceWhen" Foreground="{StaticResource Sub}" FontSize="11.5" Margin="0,2,0,0"/>
                    </StackPanel>
                </DockPanel>
                <ItemsControl x:Name="icSince" Margin="0,10,0,0">
                    <ItemsControl.ItemTemplate>
                        <DataTemplate>
                            <Grid Margin="0,5">
                                <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                                <Border Width="9" Height="9" CornerRadius="5" Background="{Binding Dot}" VerticalAlignment="Top" Margin="0,5,10,0"/>
                                <StackPanel Grid.Column="1">
                                    <TextBlock Text="{Binding Head}" FontWeight="SemiBold" TextWrapping="Wrap"/>
                                    <TextBlock Text="{Binding Detail}" Foreground="{StaticResource Sub}" FontSize="12" TextWrapping="Wrap" Margin="0,1,0,0"/>
                                </StackPanel>
                            </Grid>
                        </DataTemplate>
                    </ItemsControl.ItemTemplate>
                </ItemsControl>
                <WrapPanel Margin="0,10,0,0">
                    <Button x:Name="btnSinceNew" Content="New episodes" Style="{StaticResource AccentButton}"/>
                    <Button x:Name="btnSinceMissing" Content="Missing episodes"/>
                    <Button x:Name="btnSinceCal" Content="Calendar"/>
                </WrapPanel>
            </StackPanel>
        </Border>

        <!-- status bar -->
        <Border Grid.Row="3" Background="#13171D" BorderBrush="{StaticResource Line}" BorderThickness="0,1,0,0" Padding="16,6">
            <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="220"/></Grid.ColumnDefinitions>
                <TextBlock x:Name="txtStatus" Foreground="{StaticResource Sub}" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/>
                <ProgressBar Grid.Column="1" x:Name="pbStatus" Height="5" Maximum="100" Visibility="Hidden"/>
            </Grid>
        </Border>
    </Grid>
</Window>
'@
function New-Window([string]$xamlText) {
    $x = [xml](Convert-ThemeColours ($xamlText.Replace('<!--THEME-->', $ThemeXaml)))
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
    $names = @{}
    foreach ($n in $x.SelectNodes("//*[@*[local-name()='Name']]")) {
        $nm = $n.Attributes | Where-Object { $_.LocalName -eq 'Name' } | Select-Object -First 1
        if ($nm) { $names[$nm.Value] = $w.FindName($nm.Value) }
    }
    return @{ Window = $w; UI = $names }
}
$main = New-Window $MainXaml
Write-StartLog 'Main window built'
$Win = $main.Window
# Window and taskbar icon from assets\TV-Toolkit.ico (loaded into memory, so the file isn't kept locked).
try {
    if ($AssetsDir) {
        $ico = Join-Path $AssetsDir 'TV-Toolkit.ico'
        if (Test-Path -LiteralPath $ico) {
            $Win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([Uri]::new($ico), [Windows.Media.Imaging.BitmapCreateOptions]::None, [Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
        }
    }
} catch { Write-Verbose $_.Exception.Message }
$ui = $main.UI

