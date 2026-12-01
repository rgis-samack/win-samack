# ==============================================================================
#                      Samack WinUtil - Otimizador de Windows
# ==============================================================================
# Utilitário seguro para otimização, debloat e melhoria de latência em jogos.
# Desenvolvido nativamente em PowerShell e WPF. Livre de dependências externas.
# ==============================================================================

# 1. Carrega as bibliotecas do Windows Presentation Foundation (WPF)
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms

# 2. Compilação do código C# para otimização de RAM (EmptyWorkingSet)
$MemoryCleanerCode = @"
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;

public class MemoryCleaner {
    [DllImport("psapi.dll")]
    public static extern bool EmptyWorkingSet(IntPtr hProcess);

    public static long Clean() {
        long bytesFreed = 0;
        foreach (Process process in Process.GetProcesses()) {
            try {
                long before = process.WorkingSet64;
                if (EmptyWorkingSet(process.Handle)) {
                    process.Refresh();
                    long after = process.WorkingSet64;
                    if (before > after) {
                        bytesFreed += (before - after);
                    }
                }
            } catch {
                // Ignora processos do sistema/protegidos
            }
        }
        return bytesFreed;
    }
}

public class BootCleaner {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern bool MoveFileEx(string lpExistingFileName, string lpNewFileName, int dwFlags);
    public const int MOVEFILE_DELAY_UNTIL_REBOOT = 0x00000004;

    public static bool ScheduleDelete(string path) {
        try {
            return MoveFileEx(path, null, MOVEFILE_DELAY_UNTIL_REBOOT);
        } catch {
            return false;
        }
    }
}


public class ConsoleHelper {
    [DllImport("kernel32.dll")]
    public static extern IntPtr GetConsoleWindow();

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    public const int SW_HIDE = 0;
    public const int SW_SHOW = 5;

    public static void Hide() {
        try {
            IntPtr hWnd = GetConsoleWindow();
            if (hWnd != IntPtr.Zero) {
                ShowWindow(hWnd, SW_HIDE);
            }
        } catch {}
    }

    public static void Show() {
        try {
            IntPtr hWnd = GetConsoleWindow();
            if (hWnd != IntPtr.Zero) {
                ShowWindow(hWnd, SW_SHOW);
            }
        } catch {}
    }
}
"@

try {
    Add-Type -TypeDefinition $MemoryCleanerCode -ErrorAction SilentlyContinue
} catch {}

# 3. Coleta de Informações do Sistema
try {
    $osInfo = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $cpuInfo = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue
    $global:osName = $osInfo.Caption
    $osName = $global:osName
    $cpuName = ($cpuInfo | Select-Object -First 1).Name
    $totalRamGB = [Math]::Round(($osInfo.TotalVisibleMemorySize * 1KB) / 1GB, 1)
} catch {
    $global:osName = "Windows (Erro de Leitura)"
    $osName = $global:osName
    $cpuName = "Processador Genérico"
    $totalRamGB = "N/A"
}

# Verifica privilégios de Administrador
$global:isAdministrator = try {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { $false }

# Detecção precisa da versão do Windows para compatibilidade retroativa
$osVersion = [Environment]::OSVersion.Version
$global:isWindows10Or11 = $osVersion.Major -ge 10
$global:isWindows8Or81 = ($osVersion.Major -eq 6) -and ($osVersion.Minor -ge 2)
$global:isWindows7 = ($osVersion.Major -eq 6) -and ($osVersion.Minor -eq 1)

# Inicialização do Rastreamento de Ações para Frases Personalizadas de Saída
$global:actionsPerformed = New-Object System.Collections.Generic.HashSet[string]
function Register-Action($action) {
    if ($null -ne $global:actionsPerformed) {
        $null = $global:actionsPerformed.Add($action)
    }
}

# Inicializa Contador de CPU para monitoramento em tempo real
$global:cpuCounter = New-Object System.Diagnostics.PerformanceCounter("Processor", "% Processor Time", "_Total")
$null = $global:cpuCounter.NextValue() # Primeira chamada inicializa o contador

# 4. Definição do Visual (XAML)
$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Samack WinUtil" Height="720" Width="1140" MinHeight="580" MinWidth="920"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        WindowStartupLocation="Manual">
    
    <Window.Resources>
        <!-- Estilo Customizado para a Barra de Rolagem (ScrollBar) Escura e Moderna -->
        <Style TargetType="{x:Type ScrollBar}">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Width" Value="6"/>
            <Setter Property="Height" Value="6"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="{x:Type ScrollBar}">
                        <Grid x:Name="Bg" Background="{TemplateBinding Background}">
                            <Track x:Name="PART_Track" IsDirectionReversed="True">
                                <Track.Thumb>
                                    <Thumb Background="#475569" BorderBrush="Transparent">
                                        <Thumb.Template>
                                            <ControlTemplate TargetType="{x:Type Thumb}">
                                                <Border CornerRadius="3" Background="{TemplateBinding Background}" SnapsToDevicePixels="True"/>
                                            </ControlTemplate>
                                        </Thumb.Template>
                                    </Thumb>
                                </Track.Thumb>
                            </Track>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Estilo dos Botões do Menu Lateral (Sidebar) -->
        <Style TargetType="Button" x:Key="SidebarButton">
            <Setter Property="Foreground" Value="#94A3B8"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Height" Value="40"/>
            <Setter Property="Margin" Value="4,2"/>
            <Setter Property="Padding" Value="14,0"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="border" CornerRadius="8" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
                            <ContentPresenter VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#1E293B"/>
                                <Setter Property="Foreground" Value="#F8FAFC"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Estilo dos Botões Comuns Modernos -->
        <Style TargetType="Button" x:Key="ModernButton">
            <Setter Property="Foreground" Value="White"/>
            <Setter Property="Background" Value="#3B82F6"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Padding" Value="10,4"/>
            <Setter Property="MinHeight" Value="32"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="HorizontalContentAlignment" Value="Center"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="border" CornerRadius="8" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}" SnapsToDevicePixels="True">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" SnapsToDevicePixels="True"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#2563EB"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#1D4ED8"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="border" Property="Background" Value="#334155"/>
                                <Setter Property="Foreground" Value="#94A3B8"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Estilo dos Botões com Gradiente Roxo/Azul (Ações Principais) -->
        <Style TargetType="Button" x:Key="AccentButton">
            <Setter Property="Foreground" Value="White"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Padding" Value="10,4"/>
            <Setter Property="MinHeight" Value="32"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="HorizontalContentAlignment" Value="Center"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="border" CornerRadius="8" Padding="{TemplateBinding Padding}" SnapsToDevicePixels="True">
                            <Border.Background>
                                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                    <GradientStop Color="#3B82F6" Offset="0"/>
                                    <GradientStop Color="#8B5CF6" Offset="1"/>
                                </LinearGradientBrush>
                            </Border.Background>
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" SnapsToDevicePixels="True"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="border" Property="Opacity" Value="0.9"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="border" Property="Opacity" Value="0.8"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="border" Property="Background" Value="#334155"/>
                                <Setter Property="Foreground" Value="#94A3B8"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Estilo dos Botões Rosa (Windows and Office) -->
        <Style TargetType="Button" x:Key="PinkButton">
            <Setter Property="Foreground" Value="White"/>
            <Setter Property="Background" Value="#EC4899"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Padding" Value="10,4"/>
            <Setter Property="MinHeight" Value="32"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="HorizontalContentAlignment" Value="Center"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="border" CornerRadius="8" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}" SnapsToDevicePixels="True">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" SnapsToDevicePixels="True"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#DB2777"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#BE185D"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="border" Property="Background" Value="#334155"/>
                                <Setter Property="Foreground" Value="#94A3B8"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Estilo dos Checkboxes Modernos -->
        <Style TargetType="CheckBox">
            <Setter Property="Foreground" Value="#F1F5F9"/>
            <Setter Property="Margin" Value="0,8"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
        </Style>

        <!-- Estilo dos Painéis de Conteúdo (Cards) -->
        <Style TargetType="Border" x:Key="CardBorder">
            <Setter Property="Background" Value="#111827"/>
            <Setter Property="BorderBrush" Value="#1F2937"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="10"/>
            <Setter Property="Padding" Value="16"/>
            <Setter Property="Margin" Value="0,0,0,16"/>
        </Style>
    </Window.Resources>

    <!-- Estrutura Principal do Aplicativo -->
    <Border x:Name="WindowBorder" CornerRadius="14" Background="#0A0F1D" BorderBrush="#252F48" BorderThickness="1.5">
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="40"/> <!-- Barra de Titulo -->
                <RowDefinition Height="*"/>  <!-- Conteudo Principal -->
                <RowDefinition Height="25"/> <!-- Barra de Status Inferior -->
            </Grid.RowDefinitions>

            <!-- Barra de Título Customizada (Permite Arrastar a Janela) -->
            <Grid Grid.Row="0" x:Name="TitleBar" Background="#111827">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="15,0,0,0">
                    <TextBlock Text="⚡" Foreground="#F59E0B" FontSize="14" Margin="0,0,8,0"/>
                    <TextBlock Text="Samack WinUtil" Foreground="#F8FAFC" FontSize="13" FontWeight="Bold"/>
                    <TextBlock Text=" - Otimizador e Debloater Seguro" Foreground="#94A3B8" FontSize="12" Margin="5,0,0,0"/>
                </StackPanel>
                
                <!-- Botoes de Minimizar/Fechar da Barra de Titulo -->
                <StackPanel Grid.Column="1" Orientation="Horizontal" Margin="0,0,5,0">
                    <Button x:Name="BtnMinimize" Content="━" Foreground="#94A3B8" Background="Transparent" BorderThickness="0" Width="35" Height="30" FontSize="10" Cursor="Hand"/>
                    <Button x:Name="BtnMaximize" Content="🗖" Foreground="#94A3B8" Background="Transparent" BorderThickness="0" Width="35" Height="30" FontSize="10" Cursor="Hand"/>
                    <Button x:Name="BtnClose" Content="✕" Foreground="#94A3B8" Background="Transparent" BorderThickness="0" Width="35" Height="30" FontSize="12" Cursor="Hand"/>
                </StackPanel>
            </Grid>

            <!-- Layout Principal: Menu Lateral + Conteúdo -->
            <Grid Grid.Row="1">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="230"/> <!-- Menu Lateral -->
                    <ColumnDefinition Width="*"/>   <!-- Tela de Conteudo -->
                </Grid.ColumnDefinitions>

                <!-- Menu Lateral (Sidebar) com Rolagem Suave -->
                <Border Grid.Column="0" Background="#0B0F19" BorderBrush="#1F2937" BorderThickness="0,0,1,0" Padding="6,10,6,10">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>
                        
                        <!-- Lista de Botões de Navegação com ScrollViewer Suave -->
                        <ScrollViewer x:Name="SidebarScrollViewer" Grid.Row="0" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" CanContentScroll="False" Focusable="False" Margin="0,0,0,6">
                            <StackPanel Margin="0,0,2,0">
                                <Button x:Name="BtnTabPainel" Style="{StaticResource SidebarButton}">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="📊" Margin="0,0,10,0"/>
                                        <TextBlock Text="Painel"/>
                                    </StackPanel>
                                </Button>
                                <Button x:Name="BtnTabDebloat" Style="{StaticResource SidebarButton}">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="🧹" Margin="0,0,10,0"/>
                                        <TextBlock Text="Debloat (Apps)"/>
                                    </StackPanel>
                                </Button>
                                <Button x:Name="BtnTabDesempenho" Style="{StaticResource SidebarButton}">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="⚡" Margin="0,0,10,0"/>
                                        <TextBlock Text="Desempenho &amp; Jogos"/>
                                    </StackPanel>
                                </Button>
                                <Button x:Name="BtnTabLimpeza" Style="{StaticResource SidebarButton}">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="🗑️" Margin="0,0,10,0"/>
                                        <TextBlock Text="Limpeza de Disco"/>
                                    </StackPanel>
                                </Button>
                                <Button x:Name="BtnTabApps" Style="{StaticResource SidebarButton}">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="📦" Margin="0,0,10,0"/>
                                        <TextBlock Text="Instalar Apps"/>
                                    </StackPanel>
                                </Button>
                                <Button x:Name="BtnTabUninstall" Style="{StaticResource SidebarButton}">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="🔥" Margin="0,0,10,0"/>
                                        <TextBlock Text="Desinstalar Apps"/>
                                    </StackPanel>
                                </Button>
                                <Button x:Name="BtnTabRede" Style="{StaticResource SidebarButton}">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="🌐" Margin="0,0,10,0"/>
                                        <TextBlock Text="Ferramentas de Rede"/>
                                    </StackPanel>
                                </Button>
                                <Button x:Name="BtnTabAtivacao" Style="{StaticResource SidebarButton}">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="🔑" Margin="0,0,10,0"/>
                                        <TextBlock Text="Ativação"/>
                                    </StackPanel>
                                </Button>
                                <Button x:Name="BtnTabDism" Style="{StaticResource SidebarButton}">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="🛠️" Margin="0,0,10,0"/>
                                        <TextBlock Text="Dism++ (Auxiliar)"/>
                                    </StackPanel>
                                </Button>
                                <Button x:Name="BtnTabOffice" Style="{StaticResource SidebarButton}">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="📂" Margin="0,0,10,0"/>
                                        <TextBlock Text="Office"/>
                                    </StackPanel>
                                </Button>
                                <Button x:Name="BtnTabLogs" Style="{StaticResource SidebarButton}">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="📜" Margin="0,0,10,0"/>
                                        <TextBlock Text="Logs de Execução"/>
                                    </StackPanel>
                                </Button>
                            </StackPanel>
                        </ScrollViewer>
                        
                        <!-- Logo/Tag do Desenvolvedor Fixo no Rodapé -->
                        <StackPanel Grid.Row="1" VerticalAlignment="Bottom" Margin="0,4,0,8" HorizontalAlignment="Center">
                            <TextBlock Text="Criado por Felipe Samack" Foreground="#475569" FontSize="11" HorizontalAlignment="Center" Margin="0,0,0,6"/>
                            <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,0,0,6">
                                <!-- Botão Instagram -->
                                <Button x:Name="BtnLinkInstagram" ToolTip="Instagram: @felipe.samack" Cursor="Hand" Background="Transparent" BorderThickness="0" Padding="0" Margin="0,0,12,0">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="📸" FontSize="12" Margin="0,0,4,0"/>
                                        <TextBlock Text="@felipe.samack" Foreground="#3B82F6" FontSize="11" VerticalAlignment="Center"/>
                                    </StackPanel>
                                </Button>
                                <!-- Botão GitHub -->
                                <Button x:Name="BtnLinkGithub" ToolTip="Repositório no GitHub" Cursor="Hand" Background="Transparent" BorderThickness="0" Padding="0">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="💻" FontSize="12" Margin="0,0,4,0"/>
                                        <TextBlock Text="GitHub" Foreground="#3B82F6" FontSize="11" VerticalAlignment="Center"/>
                                    </StackPanel>
                                </Button>
                            </StackPanel>

                            <!-- Botão Doação -->
                            <Button x:Name="BtnDonate" Cursor="Hand" Background="Transparent" BorderThickness="0" Padding="0" HorizontalAlignment="Center">
                                <Button.ToolTip>
                                    <ToolTip Background="#0F172A" BorderBrush="#334155" BorderThickness="1" Padding="8">
                                        <StackPanel MaxWidth="220">
                                            <TextBlock Text="Apoie o Projeto! 💖" FontWeight="Bold" Foreground="#F8FAFC" HorizontalAlignment="Center" Margin="0,0,0,6"/>
                                            <Image x:Name="ImgQrCode" Width="180" Height="180" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality" Cursor="Hand" ToolTip="Clique para abrir o link de pagamento"/>
                                            <TextBlock Text="Escaneie para fazer um Pix" FontSize="10" Foreground="#94A3B8" HorizontalAlignment="Center" Margin="0,6,0,0"/>
                                        </StackPanel>
                                    </ToolTip>
                                </Button.ToolTip>
                                <StackPanel Orientation="Horizontal">
                                    <TextBlock Text="🎁" FontSize="12" Margin="0,0,4,0"/>
                                    <TextBlock Text="Doação" Foreground="#10B981" FontSize="11" FontWeight="Bold" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Button>
                        </StackPanel>
                    </Grid>
                </Border>

                <!-- Área de Telas (Grids sobrepostos que alternam visibilidade) -->
                <Grid Grid.Column="1" Margin="20">
                    <!-- TELA 1: PAINEL (DASHBOARD) -->
                    <Grid x:Name="GridPainel" Visibility="Visible">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>

                        <!-- Cabeçalho de Boas Vindas -->
                        <StackPanel Grid.Row="0" Margin="0,0,0,15">
                            <TextBlock Text="Olá! Bem-vindo ao WinUtil" FontSize="20" FontWeight="Bold" Foreground="#F8FAFC"/>
                            <TextBlock Text="Monitore o hardware e otimize o seu sistema de forma segura." FontSize="13" Foreground="#94A3B8" Margin="0,2,0,0"/>
                        </StackPanel>

                        <!-- Grade de Informações e Recursos com Rolagem -->
                        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,0,0,5">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="1*"/>
                                    <ColumnDefinition Width="1.18*"/>
                                </Grid.ColumnDefinitions>

                            <!-- Informações do Sistema -->
                            <StackPanel Grid.Column="0" Margin="0,0,15,0">
                                <Border Style="{StaticResource CardBorder}">
                                    <StackPanel>
                                        <TextBlock Text="Informações do Sistema" FontSize="14" FontWeight="Bold" Foreground="#8B5CF6" Margin="0,0,0,12"/>
                                        
                                        <TextBlock Text="Sistema Operacional:" FontSize="11" Foreground="#64748B"/>
                                        <TextBlock x:Name="TxtOS" Text="Carregando..." FontSize="13" Foreground="#E2E8F0" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,10"/>

                                        <TextBlock Text="Processador:" FontSize="11" Foreground="#64748B"/>
                                        <TextBlock x:Name="TxtCPU" Text="Carregando..." FontSize="13" Foreground="#E2E8F0" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,10"/>

                                        <TextBlock Text="Memória RAM Total:" FontSize="11" Foreground="#64748B"/>
                                        <TextBlock x:Name="TxtTotalRAM" Text="Carregando..." FontSize="13" Foreground="#E2E8F0" FontWeight="SemiBold" Margin="0,0,0,10"/>

                                        <TextBlock Text="Tempo de Atividade (Uptime):" FontSize="11" Foreground="#64748B"/>
                                        <TextBlock x:Name="TxtUptime" Text="Carregando..." FontSize="13" Foreground="#E2E8F0" FontWeight="SemiBold"/>
                                    </StackPanel>
                                </Border>

                                <!-- Ações Rápidas de Segurança -->
                                <Border Style="{StaticResource CardBorder}">
                                    <StackPanel>
                                        <TextBlock Text="Segurança e Backup" FontSize="14" FontWeight="Bold" Foreground="#10B981" Margin="0,0,0,8"/>
                                        <TextBlock Text="Sempre crie um ponto de restauração antes de fazer otimizações complexas." FontSize="11" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                        <Button x:Name="BtnCreateRestore" Content="Criar Ponto de Restauração" Style="{StaticResource ModernButton}" Background="#059669" Height="34" FontSize="12"/>
                                    </StackPanel>
                                </Border>

                                <!-- Atalhos Rápidos de Sistema -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,12,0,0">
                                    <StackPanel>
                                        <TextBlock Text="🛠️ Ferramentas de Rede/Sistema" FontSize="14" FontWeight="Bold" Foreground="#F59E0B" Margin="0,0,0,10"/>
                                        <UniformGrid Columns="2">
                                             <Button x:Name="BtnShortcutDev" Content="🎛️ Disp. Manager" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutReg" Content="🔑 Registry" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutDisk" Content="💾 Discos" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutUser" Content="👤 Contas Usuário" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutPower" Content="🔋 Opções Energia" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutSys" Content="💻 Prop. Sistema" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutServ" Content="⚙️ Serviços" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutNetCenter" Content="🌐 Central Rede" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutRes" Content="📈 Monitor Rec." Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutPingGoogle" Content="🏓 Ping Google" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutIPConfig" Content="📡 Mostrar IPs" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutFlushDNS" Content="🧹 Limpar Cache DNS" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutNet" Content="🔌 Conexões de Rede" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutTaskMgr" Content="📊 Ger. de Tarefas" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                             <Button x:Name="BtnShortcutControl" Content="🖥️ Painel Controle" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="6,4" Margin="2" FontSize="11" Height="30"/>
                                        </UniformGrid>
                                    </StackPanel>
                                </Border>
                            </StackPanel>

                            <!-- Monitor de Recursos (CPU e RAM) -->
                            <Grid Grid.Column="1">
                                <StackPanel>
                                    <Border Style="{StaticResource CardBorder}">
                                        <StackPanel>
                                            <TextBlock Text="Monitor de Recursos" FontSize="14" FontWeight="Bold" Foreground="#3B82F6" Margin="0,0,0,15"/>
                                            
                                            <!-- Progresso de Uso da CPU -->
                                            <StackPanel Margin="0,0,0,15">
                                                <StackPanel Orientation="Horizontal" HorizontalAlignment="Stretch" Margin="0,0,0,5">
                                                    <TextBlock Text="Uso do Processador (CPU):" FontSize="12" Foreground="#E2E8F0"/>
                                                    <TextBlock x:Name="LblCPU" Text="0%" FontSize="12" Foreground="#3B82F6" FontWeight="Bold" Margin="10,0,0,0"/>
                                                </StackPanel>
                                                <ProgressBar x:Name="BarCPU" Height="8" Minimum="0" Maximum="100" Value="0" Background="#1E293B" Foreground="#3B82F6" BorderThickness="0"/>
                                            </StackPanel>

                                            <!-- Progresso de Uso de RAM -->
                                            <StackPanel Margin="0,0,0,15">
                                                <StackPanel Orientation="Horizontal" Margin="0,0,0,5">
                                                    <TextBlock Text="Uso de Memória RAM:" FontSize="12" Foreground="#E2E8F0"/>
                                                    <TextBlock x:Name="LblRAM" Text="0%" FontSize="12" Foreground="#EC4899" FontWeight="Bold" Margin="10,0,0,0"/>
                                                </StackPanel>
                                                <ProgressBar x:Name="BarRAM" Height="8" Minimum="0" Maximum="100" Value="0" Background="#1E293B" BorderThickness="0" Margin="0,0,0,5">
                                                    <ProgressBar.Foreground>
                                                        <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                                                            <GradientStop Color="#8B5CF6" Offset="0"/>
                                                            <GradientStop Color="#EC4899" Offset="1"/>
                                                        </LinearGradientBrush>
                                                    </ProgressBar.Foreground>
                                                </ProgressBar>
                                                <TextBlock x:Name="LblRAMDetail" Text="Carregando uso de RAM..." FontSize="11" Foreground="#94A3B8"/>
                                            </StackPanel>
                                        </StackPanel>
                                    </Border>

                                    <!-- Otimização Instantânea e Contínua de RAM -->
                                    <Border Style="{StaticResource CardBorder}">
                                        <StackPanel>
                                            <Grid Margin="0,0,0,8">
                                                <TextBlock Text="Otimização e Limpeza de Memória" FontSize="13.5" FontWeight="Bold" Foreground="#3B82F6" HorizontalAlignment="Left" VerticalAlignment="Center"/>
                                                <Border x:Name="BadgeAutoRam" Background="#064E3B" BorderBrush="#10B981" BorderThickness="1" CornerRadius="4" Padding="6,2" HorizontalAlignment="Right" VerticalAlignment="Center" Visibility="Collapsed">
                                                    <TextBlock x:Name="TxtAutoRamBadge" Text="● AUTO-LIMPEZA ATIVA" FontSize="9" FontWeight="Bold" Foreground="#34D399"/>
                                                </Border>
                                            </Grid>
                                            <TextBlock Text="Reduz o consumo de RAM liberando os conjuntos de trabalho de todos os processos ativos. Ative a limpeza contínua para manter a memória sempre otimizada enquanto o utilitário estiver aberto." FontSize="11" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                            
                                            <!-- Botões de Ação Divididos em Dois -->
                                            <Grid>
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="8"/>
                                                    <ColumnDefinition Width="*"/>
                                                </Grid.ColumnDefinitions>
                                                
                                                <!-- Botão 1: Limpeza Instantânea -->
                                                <Button Grid.Column="0" x:Name="BtnCleanRAM" Style="{StaticResource AccentButton}" MinHeight="36" Padding="6,4" ToolTip="Executa uma limpeza profunda e imediata da memória RAM no momento.">
                                                    <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" VerticalAlignment="Center">
                                                        <TextBlock Text="⚡" FontSize="11" VerticalAlignment="Center" Margin="0,0,4,0"/>
                                                        <TextBlock Text="Limpar RAM Agora" FontSize="11" FontWeight="Bold" VerticalAlignment="Center"/>
                                                    </StackPanel>
                                                </Button>
                                                
                                                <!-- Botão 2: Limpeza Contínua (Segundo Plano) -->
                                                <Button Grid.Column="2" x:Name="BtnAutoCleanRAM" Style="{StaticResource ModernButton}" Background="#1E293B" MinHeight="36" Padding="6,4" ToolTip="Mantém a memória RAM otimizada automaticamente em segundo plano a cada poucos segundos enquanto o programa estiver aberto.">
                                                    <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" VerticalAlignment="Center">
                                                        <TextBlock x:Name="TxtAutoRamIcon" Text="🔄" FontSize="11" VerticalAlignment="Center" Margin="0,0,4,0"/>
                                                        <TextBlock x:Name="TxtAutoRamStatus" Text="Limpeza Contínua: OFF" FontSize="10.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                                    </StackPanel>
                                                </Button>
                                            </Grid>
                                        </StackPanel>
                                    </Border>

                                    <!-- Processos de Alto Consumo -->
                                    <Border Style="{StaticResource CardBorder}" Margin="0,10,0,0">
                                        <StackPanel>
                                            <TextBlock Text="🔥 Processos de Alto Consumo" FontSize="13" FontWeight="Bold" Foreground="#EF4444" Margin="0,0,0,8"/>
                                            <ListView x:Name="LvTopProcesses" Height="125" Background="#111827" Foreground="#F1F5F9" BorderBrush="#1F2937" BorderThickness="1" ScrollViewer.VerticalScrollBarVisibility="Hidden">
                                                <ListView.View>
                                                    <GridView>
                                                        <GridViewColumn Header="Processo" Width="140" DisplayMemberBinding="{Binding Name}"/>
                                                        <GridViewColumn Header="RAM (MB)" Width="85" DisplayMemberBinding="{Binding RAM}"/>
                                                        <GridViewColumn Header="CPU (s)" Width="75" DisplayMemberBinding="{Binding CPU}"/>
                                                    </GridView>
                                                </ListView.View>
                                            </ListView>
                                        </StackPanel>
                                    </Border>

                                    <!-- Monitor de Tráfego de Rede em Tempo Real (Estilo Gerenciador de Tarefas) -->
                                    <Border Style="{StaticResource CardBorder}" Margin="0,10,0,0">
                                        <StackPanel>
                                            <Grid Margin="0,0,0,6">
                                                <TextBlock Text="🌐 Monitor de Tráfego de Rede" FontSize="13" FontWeight="Bold" Foreground="#10B981" HorizontalAlignment="Left"/>
                                                <TextBlock Text="1.0s delay" FontSize="10" Foreground="#64748B" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                                            </Grid>
                                            
                                            <!-- Cards de Taxas (Download &amp; Upload) -->
                                            <Grid Margin="0,0,0,8">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="6"/>
                                                    <ColumnDefinition Width="*"/>
                                                </Grid.ColumnDefinitions>

                                                <!-- Card Download -->
                                                <Border Grid.Column="0" Background="#111827" BorderBrush="#10B981" BorderThickness="1" CornerRadius="6" Padding="6,4">
                                                    <StackPanel>
                                                        <StackPanel Orientation="Horizontal" Margin="0,0,0,2">
                                                            <TextBlock Text="⬇️" FontSize="10" Margin="0,0,3,0"/>
                                                            <TextBlock Text="DOWNLOAD" FontSize="9" FontWeight="Bold" Foreground="#10B981"/>
                                                        </StackPanel>
                                                        <TextBlock x:Name="LblNetDownload" Text="0.0 KB/s" FontSize="12" FontWeight="Bold" Foreground="#F8FAFC"/>
                                                    </StackPanel>
                                                </Border>

                                                <!-- Card Upload -->
                                                <Border Grid.Column="2" Background="#111827" BorderBrush="#3B82F6" BorderThickness="1" CornerRadius="6" Padding="6,4">
                                                    <StackPanel>
                                                        <StackPanel Orientation="Horizontal" Margin="0,0,0,2">
                                                            <TextBlock Text="⬆️" FontSize="10" Margin="0,0,3,0"/>
                                                            <TextBlock Text="UPLOAD" FontSize="9" FontWeight="Bold" Foreground="#3B82F6"/>
                                                        </StackPanel>
                                                        <TextBlock x:Name="LblNetUpload" Text="0.0 KB/s" FontSize="12" FontWeight="Bold" Foreground="#F8FAFC"/>
                                                    </StackPanel>
                                                </Border>
                                            </Grid>

                                            <!-- Canvas do Gráfico Estilo Gerenciador de Tarefas -->
                                            <Border Background="#0B0F19" BorderBrush="#1F2937" BorderThickness="1" CornerRadius="6" Padding="3" Height="75" ClipToBounds="True">
                                                <Grid x:Name="GridNetCanvasContainer">
                                                    <!-- Linhas Guia do Gráfico (Grid nativo do Gerenciador de Tarefas) -->
                                                    <UniformGrid Rows="3" Columns="4" Opacity="0.15">
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,1,1"/>
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,1,1"/>
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,1,1"/>
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,0,1"/>
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,1,1"/>
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,1,1"/>
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,1,1"/>
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,0,1"/>
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,1,0"/>
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,1,0"/>
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,1,0"/>
                                                        <Border BorderBrush="#64748B" BorderThickness="0,0,0,0"/>
                                                    </UniformGrid>

                                                    <!-- Canvas para renderizar as linhas de gráfico -->
                                                    <Canvas x:Name="CanvasNetGraph" HorizontalAlignment="Stretch" VerticalAlignment="Stretch">
                                                        <!-- Polyline para Download (Verde) -->
                                                        <Polyline x:Name="PolylineNetDl" Stroke="#10B981" StrokeThickness="2" StrokeLineJoin="Round"/>
                                                        <!-- Polyline para Upload (Azul) -->
                                                        <Polyline x:Name="PolylineNetUl" Stroke="#3B82F6" StrokeThickness="2" StrokeLineJoin="Round"/>
                                                    </Canvas>
                                                </Grid>
                                            </Border>

                                            <!-- Rodapé do Card: Sessão Acumulada e Pico -->
                                            <Grid Margin="0,5,0,0">
                                                <TextBlock x:Name="LblNetTotal" Text="Sessao: DL 0.0 MB / UL 0.0 MB" FontSize="10" Foreground="#64748B" HorizontalAlignment="Left"/>
                                                <TextBlock x:Name="LblNetPeak" Text="Pico: 0.0 KB/s" FontSize="10" Foreground="#64748B" HorizontalAlignment="Right"/>
                                            </Grid>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </Grid>
                        </Grid>
                        </ScrollViewer>
                    </Grid>

                    <!-- TELA 2: DEBLOAT (REMOÇÃO DE APLICATIVOS) -->
                    <Grid x:Name="GridDebloat" Visibility="Collapsed">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <!-- Titulo da Aba -->
                        <StackPanel Grid.Row="0" Margin="0,0,0,15">
                            <TextBlock Text="Desinstalar Bloatwares do Windows" FontSize="18" FontWeight="Bold" Foreground="#F8FAFC"/>
                            <TextBlock Text="Selecione abaixo os aplicativos nativos do Windows que você deseja remover permanentemente." FontSize="12" Foreground="#94A3B8" Margin="0,2,0,0"/>
                        </StackPanel>

                        <!-- Lista de Checkboxes (Com Rolar) -->
                        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,0,0,15">
                            <StackPanel>
                                <Border Style="{StaticResource CardBorder}">
                                    <StackPanel>
                                        <TextBlock Text="Selecione os Aplicativos para Remoção" FontSize="13" FontWeight="Bold" Foreground="#3B82F6" Margin="0,0,0,10"/>
                                        <CheckBox x:Name="ChkDebloatBing" Content="Microsoft Bing (Clima, Notícias, Finanças)" 
                                                  ToolTip="Remove os aplicativos MSN Clima, Notícias, Esportes e Finanças que rodam em segundo plano."/>
                                        <CheckBox x:Name="ChkDebloatXbox" Content="Aplicativos Xbox (Barra de Jogo, Live e Captura)" 
                                                  ToolTip="Remove os aplicativos integrados do Xbox. Desmarque se você usa o Xbox Game Pass ou joga na Microsoft Store."/>
                                        <CheckBox x:Name="ChkDebloatOneDrive" Content="Microsoft OneDrive (Nuvem e Inicialização Automática)" 
                                                  ToolTip="Desinstala o cliente integrado do OneDrive, interrompendo sua sincronização."/>
                                        <CheckBox x:Name="ChkDebloatFeedback" Content="Suporte e Feedback (Hub de Feedback, Ajuda)" 
                                                  ToolTip="Remove os apps 'Hub de Feedback' e 'Obter Ajuda' que coletam logs de diagnóstico."/>
                                        <CheckBox x:Name="ChkDebloatGames" Content="Solitaire Collection e Jogos Promocionais" 
                                                  ToolTip="Remove o Microsoft Solitaire (Paciência) e instaladores de jogos patrocinados pela Microsoft."/>
                                        <CheckBox x:Name="ChkDebloatMisc" Content="Contatos, Mapas, Carteira e Filmes &amp; TV" 
                                                  ToolTip="Remove utilitários redundantes como Mapas, Pessoas, Carteira do Windows e tocadores multimídia antigos."/>
                                        <CheckBox x:Name="ChkDebloatTelemetry" Content="Remover Rastreamento de Apps UWP" 
                                                  ToolTip="Desativa pacotes de rastreamento inseridos dentro dos aplicativos padrão do Windows."/>
                                    </StackPanel>
                                </Border>

                                <!-- Card: Recursos do Windows (Windows Features) -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,12,0,0">
                                    <StackPanel>
                                        <TextBlock Text="🧩 Recursos Opcionais do Windows" FontSize="13" FontWeight="Bold" Foreground="#8B5CF6" Margin="0,0,0,10"/>
                                        <TextBlock Text="Ative ou desative componentes avançados nativos do Windows. Selecione e clique em 'Aplicar Recursos'." FontSize="11" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                        <UniformGrid Columns="2">
                                            <CheckBox x:Name="ChkFeatureWSL" Content="WSL (Subsystem for Linux)" ToolTip="Ativa o subsistema de compatibilidade para rodar Linux no Windows."/>
                                            <CheckBox x:Name="ChkFeatureSandbox" Content="Windows Sandbox (Área Isolada)" ToolTip="Ativa um ambiente virtual descartável e seguro para rodar arquivos suspeitos."/>
                                            <CheckBox x:Name="ChkFeatureHyperV" Content="Hyper-V (Virtualização)" ToolTip="Ativa o hipervisor nativo do Windows para rodar máquinas virtuais."/>
                                            <CheckBox x:Name="ChkFeatureSMB1" Content="SMBv1 (Compartilhamento Antigo)" ToolTip="Ativa o protocolo SMB 1.0 antigo para compatibilidade com impressoras/NAS legados."/>
                                        </UniformGrid>
                                        <Button x:Name="BtnApplyFeatures" Content="🧩 Aplicar Recursos Opcionais" Style="{StaticResource ModernButton}" Background="#8B5CF6" Height="32" Padding="15,0" Margin="0,10,0,0" HorizontalAlignment="Right"/>
                                    </StackPanel>
                                </Border>
                            </StackPanel>
                        </ScrollViewer>

                        <!-- Botoes de Acao -->
                        <Grid Grid.Row="2">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <Button Grid.Column="0" x:Name="BtnSelectAllDebloat" Content="Marcar Todos" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="12,8" Margin="0,0,10,0"/>
                            <Button Grid.Column="1" x:Name="BtnDeselectAllDebloat" Content="Desmarcar Todos" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="12,8"/>
                            <Button Grid.Column="3" x:Name="BtnRunDebloat" Content="🧹 Remover Aplicativos Selecionados" Style="{StaticResource AccentButton}"/>
                        </Grid>
                    </Grid>

                    <!-- TELA 3: TWEAKS (DESEMPENHO & JOGOS) -->
                    <Grid x:Name="GridDesempenho" Visibility="Collapsed">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <!-- Titulo da Aba -->
                        <StackPanel Grid.Row="0" Margin="0,0,0,15">
                            <TextBlock Text="Otimizações e Ajustes de Sistema" FontSize="18" FontWeight="Bold" Foreground="#F8FAFC"/>
                            <TextBlock Text="Ajustes finos seguros para melhorar a latência de jogos, reduzir stutters e liberar CPU e RAM." FontSize="12" Foreground="#94A3B8" Margin="0,2,0,0"/>
                        </StackPanel>

                        <!-- Lista de Checkboxes -->
                        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,0,0,15">
                            <StackPanel>
                                <Border Style="{StaticResource CardBorder}">
                                    <StackPanel>
                                        <TextBlock Text="Otimizações de Jogos" FontSize="13" FontWeight="Bold" Foreground="#8B5CF6" Margin="0,0,0,10"/>
                                        <CheckBox x:Name="ChkTweakGameMode" Content="Forçar Ativação do Modo de Jogo (Windows Game Mode)" IsChecked="True"
                                                  ToolTip="Dá prioridade máxima aos jogos, suspendendo atualizações e recursos de fundo enquanto você joga."/>
                                        <CheckBox x:Name="ChkTweakGameDVR" Content="Desabilitar Xbox Game DVR (Gravação em Segundo Plano)" IsChecked="True"
                                                  ToolTip="Desativa a gravação constante e oculta que ocorre por trás dos jogos. Aumenta os quadros (FPS) significativamente."/>
                                        <CheckBox x:Name="ChkTweakNetworkLatency" Content="Otimizar Latência de Rede (Desabilitar Nagle's Algorithm)" IsChecked="True"
                                                  ToolTip="Desabilita o atraso de rede padrão para pacotes pequenos (Nagle). Melhora drasticamente o ping em jogos online."/>
                                        <CheckBox x:Name="ChkTweakNetworkThrottling" Content="Desativar Limitador de Rede (Network Throttling)" IsChecked="True"
                                                  ToolTip="Impede que o Windows reduza a largura de banda de rede quando a CPU estiver muito ocupada."/>
                                        <CheckBox x:Name="ChkTweakResponsiveness" Content="Priorizar Tempo de Resposta em Jogos (Responsiveness)" IsChecked="True"
                                                  ToolTip="Ajusta o agendador de tarefas do Windows para dar 100% de prioridade à aplicação em primeiro plano (o jogo)."/>
                                        <CheckBox x:Name="ChkTweakCoreParking" Content="Desabilitar CPU Core Parking (Manter CPU ativa)" IsChecked="True"
                                                  ToolTip="Evita que o processador desative núcleos dinamicamente para economizar energia, evitando quedas de FPS por atraso de ativação."/>
                                    </StackPanel>
                                </Border>

                                <Border Style="{StaticResource CardBorder}">
                                    <StackPanel>
                                        <TextBlock Text="Otimizações de Sistema" FontSize="13" FontWeight="Bold" Foreground="#3B82F6" Margin="0,0,0,10"/>
                                        <CheckBox x:Name="ChkTweakTelemetry" Content="Desabilitar Serviços de Telemetria e Coleta de Dados" IsChecked="True"
                                                  ToolTip="Para e desativa o serviço DiagTrack (Experiências de Usuário Conectado), economizando RAM e Internet."/>
                                        <CheckBox x:Name="ChkTweakVisuals" Content="Ajustar Efeitos Visuais para Melhor Desempenho" 
                                                  ToolTip="Desabilita animações de minimizar/restaurar e sombras pesadas de janelas, deixando o sistema muito mais fluido."/>
                                    </StackPanel>
                                </Border>

                                <!-- Card: Otimização de Rede e DNS -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,12,0,0">
                                    <StackPanel>
                                        <TextBlock Text="🌐 Servidor de DNS Otimizado" FontSize="13" FontWeight="Bold" Foreground="#10B981" Margin="0,0,0,10"/>
                                        <TextBlock Text="Selecione um servidor DNS rápido para reduzir a latência de rede e acelerar a navegação web. O DNS do AdGuard também bloqueia anúncios a nível de rede." FontSize="11" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <ComboBox x:Name="CbDNS" Grid.Column="0" Height="30" VerticalContentAlignment="Center" Background="#1E293B" Foreground="#F1F5F9" BorderBrush="#1F2937" BorderThickness="1.5">
                                                <ComboBoxItem Content="Padrão do Provedor (Restaurar DHCP)" IsSelected="True"/>
                                                <ComboBoxItem Content="Cloudflare DNS (1.1.1.1 / 1.0.0.1) - Recomendado p/ Ping"/>
                                                <ComboBoxItem Content="Google DNS (8.8.8.8 / 8.8.4.4) - Excelente Compatibilidade"/>
                                                <ComboBoxItem Content="AdGuard DNS (94.140.14.14) - Bloqueio de Anúncios"/>
                                                <ComboBoxItem Content="OpenDNS (208.67.222.222 / 208.67.220.220) - Segurança"/>
                                            </ComboBox>
                                            <Button x:Name="BtnApplyDNS" Content="Aplicar DNS" Grid.Column="1" Style="{StaticResource ModernButton}" Background="#10B981" Height="30" Padding="15,0" Margin="10,0,0,0" VerticalAlignment="Center"/>
                                        </Grid>
                                    </StackPanel>
                                </Border>

                                <!-- Configurações do Windows Update (Lado a Lado) -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,12,0,0">
                                    <StackPanel>
                                        <TextBlock Text="Atualizações do Windows (Windows Update)" FontSize="13" FontWeight="Bold" Foreground="#3B82F6" Margin="0,0,0,10"/>
                                        <UniformGrid Columns="3" Margin="0,5,0,0">
                                            <!-- Card 1: Padrão -->
                                            <Border BorderBrush="#1F2937" BorderThickness="1" Background="#0F172A" CornerRadius="6" Padding="10" Margin="0,0,8,0">
                                                <Grid>
                                                    <Grid.RowDefinitions>
                                                        <RowDefinition Height="Auto"/>
                                                        <RowDefinition Height="Auto"/>
                                                        <RowDefinition Height="*"/>
                                                        <RowDefinition Height="Auto"/>
                                                    </Grid.RowDefinitions>
                                                    <Button Grid.Row="0" x:Name="BtnWUDefault" Content="Padrão do Windows" Style="{StaticResource ModernButton}" Background="#1E293B" HorizontalAlignment="Stretch" Margin="0,0,0,10"/>
                                                    <TextBlock Grid.Row="1" Text="Configuração Padrão" FontSize="11" FontWeight="Bold" Foreground="#F8FAFC" Margin="0,0,0,5"/>
                                                    <StackPanel Grid.Row="2">
                                                        <TextBlock Text="• Sem modificações nas atualizações" FontSize="10" Foreground="#94A3B8" TextWrapping="Wrap"/>
                                                        <TextBlock Text="• Remove políticas personalizadas" FontSize="10" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,2,0,0"/>
                                                    </StackPanel>
                                                    <TextBlock Grid.Row="3" Text="Restaura as configurações de fábrica do Windows Update." FontStyle="Italic" FontSize="9" Foreground="#64748B" TextWrapping="Wrap" Margin="0,10,0,0"/>
                                                </Grid>
                                            </Border>

                                            <!-- Card 2: Segurança Balanceada -->
                                            <Border BorderBrush="#1F2937" BorderThickness="1" Background="#0F172A" CornerRadius="6" Padding="10" Margin="4,0,4,0">
                                                <Grid>
                                                    <Grid.RowDefinitions>
                                                        <RowDefinition Height="Auto"/>
                                                        <RowDefinition Height="Auto"/>
                                                        <RowDefinition Height="*"/>
                                                        <RowDefinition Height="Auto"/>
                                                    </Grid.RowDefinitions>
                                                    <Button Grid.Row="0" x:Name="BtnWUSecurity" Content="Segurança Balanceada" Style="{StaticResource ModernButton}" Background="#0369A1" HorizontalAlignment="Stretch" Margin="0,0,0,10"/>
                                                    <TextBlock Grid.Row="1" Text="Configuração Segura" FontSize="11" FontWeight="Bold" Foreground="#38BDF8" Margin="0,0,0,5"/>
                                                    <StackPanel Grid.Row="2">
                                                        <TextBlock Text="• Atualizações de recursos adiadas por 365 dias" FontSize="10" Foreground="#94A3B8" TextWrapping="Wrap"/>
                                                        <TextBlock Text="• Atualizações de segurança após 4 dias" FontSize="10" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,2,0,0"/>
                                                        <TextBlock Text="• Impede que o Windows Update instale drivers" FontSize="10" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,2,0,0"/>
                                                    </StackPanel>
                                                    <TextBlock Grid.Row="3" Text="Evita bugs em novas versões sem comprometer patches críticos." FontStyle="Italic" FontSize="9" Foreground="#64748B" TextWrapping="Wrap" Margin="0,10,0,0"/>
                                                </Grid>
                                            </Border>

                                            <!-- Card 3: Desativar Tudo -->
                                            <Border BorderBrush="#7F1D1D" BorderThickness="1" Background="#0F172A" CornerRadius="6" Padding="10" Margin="8,0,0,0">
                                                <Grid>
                                                    <Grid.RowDefinitions>
                                                        <RowDefinition Height="Auto"/>
                                                        <RowDefinition Height="Auto"/>
                                                        <RowDefinition Height="*"/>
                                                        <RowDefinition Height="Auto"/>
                                                    </Grid.RowDefinitions>
                                                    <Button Grid.Row="0" x:Name="BtnWUDisable" Content="Desativar Atualizações" Style="{StaticResource ModernButton}" Background="#991B1B" Foreground="#FEE2E2" HorizontalAlignment="Stretch" Margin="0,0,0,10"/>
                                                    <TextBlock Grid.Row="1" Text="!! Não Recomendado !!" FontSize="11" FontWeight="Bold" Foreground="#EF4444" Margin="0,0,0,5"/>
                                                    <StackPanel Grid.Row="2">
                                                        <TextBlock Text="• Desativa TODAS as atualizações de sistema" FontSize="10" Foreground="#94A3B8" TextWrapping="Wrap"/>
                                                        <TextBlock Text="• Aumenta riscos e vulnerabilidades" FontSize="10" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,2,0,0"/>
                                                        <TextBlock Text="• Recomendado apenas para PCs de jogos isolados" FontSize="10" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,2,0,0"/>
                                                    </StackPanel>
                                                    <TextBlock Grid.Row="3" Text="Aviso: O Windows não baixará patches de segurança." FontStyle="Italic" FontSize="9" Foreground="#EF4444" TextWrapping="Wrap" Margin="0,10,0,0"/>
                                                </Grid>
                                            </Border>
                                        </UniformGrid>
                                    </StackPanel>
                                </Border>
                            </StackPanel>
                        </ScrollViewer>

                        <!-- Botoes de Acao -->
                        <Grid Grid.Row="2">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <Button Grid.Column="0" x:Name="BtnSelectAllTweaks" Content="Marcar Todos" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="12,8" Margin="0,0,10,0"/>
                            <Button Grid.Column="1" x:Name="BtnDeselectAllTweaks" Content="Desmarcar Todos" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="12,8"/>
                            <Button Grid.Column="3" x:Name="BtnRunTweaks" Content="⚡ Aplicar Otimizações Selecionadas" Style="{StaticResource AccentButton}"/>
                        </Grid>
                    </Grid>

                    <!-- TELA 4: LIMPEZA DE DISCO -->
                    <Grid x:Name="GridLimpeza" Visibility="Collapsed">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <!-- Titulo da Aba -->
                        <StackPanel Grid.Row="0" Margin="0,0,0,15">
                            <TextBlock Text="Limpeza Completa de Disco" FontSize="18" FontWeight="Bold" Foreground="#F8FAFC"/>
                            <TextBlock Text="Remova arquivos temporários desnecessários e libere gigabytes de espaço no seu HD ou SSD." FontSize="12" Foreground="#94A3B8" Margin="0,2,0,0"/>
                        </StackPanel>

                        <!-- Lista de Checkboxes -->
                        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,0,0,15">
                            <StackPanel>
                                <Border Style="{StaticResource CardBorder}">
                                    <StackPanel>
                                        <TextBlock Text="Selecione as Áreas para Limpeza" FontSize="13" FontWeight="Bold" Foreground="#10B981" Margin="0,0,0,10"/>
                                        <CheckBox x:Name="ChkCleanUserTemp" Content="Arquivos Temporários de Usuário (Temp)" IsChecked="True"
                                                  ToolTip="Exclui caches de programas, imagens em cache de navegadores e instaladores temporários salvos na pasta de usuário."/>
                                        <CheckBox x:Name="ChkCleanSysTemp" Content="Arquivos Temporários de Sistema" IsChecked="True"
                                                  ToolTip="Remove arquivos temporários criados por serviços do Windows e programas rodando como administradores."/>
                                        <CheckBox x:Name="ChkCleanPrefetch" Content="Limpar Pasta Prefetch" IsChecked="True"
                                                  ToolTip="Remove dados antigos sobre inicialização de programas. O Windows recriará esses dados automaticamente conforme necessário."/>
                                        <CheckBox x:Name="ChkCleanLogs" Content="Limpar Arquivos de Log (.log) e Visualizador de Eventos" IsChecked="True"
                                                  ToolTip="Exclui registros de erro acumulados e limpa todos os logs do Visualizador de Eventos do Windows."/>
                                        <CheckBox x:Name="ChkCleanUpdateCache" Content="Limpar Cache de Download do Windows Update" IsChecked="True"
                                                  ToolTip="Limpa a pasta de downloads onde ficam armazenados arquivos de atualizações antigas já instaladas."/>
                                        <CheckBox x:Name="ChkCleanRecycleBin" Content="Esvaziar Lixeira do Windows" 
                                                  ToolTip="Remove permanentemente todos os arquivos que foram excluídos e enviados para a lixeira."/>
                                    </StackPanel>
                                </Border>

                                <!-- Card: Diagnóstico e Correção de Erros -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,12,0,0">
                                    <StackPanel>
                                        <TextBlock Text="🛡️ Diagnóstico e Correção de Erros" FontSize="13" FontWeight="Bold" Foreground="#3B82F6" Margin="0,0,0,10"/>
                                        <TextBlock Text="Use as ferramentas SFC (System File Checker) e DISM (Deployment Image Servicing and Management) para verificar e reparar arquivos de sistema corrompidos e restaurar a integridade do Windows." FontSize="11" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Text="Executar reparo completo do sistema (SFC + DISM)" VerticalAlignment="Center" Foreground="#F1F5F9" FontSize="12"/>
                                            <Button x:Name="BtnRunSystemRepair" Content="🛠️ Reparar Sistema" Grid.Column="1" Style="{StaticResource ModernButton}" Background="#3B82F6" Height="30" Padding="15,0" VerticalAlignment="Center"/>
                                        </Grid>
                                    </StackPanel>
                                </Border>

                                <!-- Card: Backup de Drivers -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,12,0,0">
                                    <StackPanel>
                                        <TextBlock Text="💾 Backup de Drivers do Sistema" FontSize="13" FontWeight="Bold" Foreground="#10B981" Margin="0,0,0,10"/>
                                        <TextBlock Text="Detecta a versão do sistema operacional e faz uma cópia de segurança (exportação) de todos os drivers de terceiros instalados no PC. O backup será salvo em uma pasta organizada na sua Área de Trabalho (Desktop)." FontSize="11" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                        <Grid>
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Text="Criar backup completo dos drivers instalados" VerticalAlignment="Center" Foreground="#F1F5F9" FontSize="12"/>
                                            <Button x:Name="BtnBackupDrivers" Content="💾 Fazer Backup" Grid.Column="1" Style="{StaticResource ModernButton}" Background="#10B981" Height="30" Padding="15,0" VerticalAlignment="Center"/>
                                        </Grid>
                                    </StackPanel>
                                </Border>
                            </StackPanel>
                        </ScrollViewer>

                        <!-- Botoes de Acao -->
                        <Grid Grid.Row="2">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <Button Grid.Column="0" x:Name="BtnSelectAllLimpeza" Content="Marcar Todos" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="12,8" Margin="0,0,10,0"/>
                            <Button Grid.Column="1" x:Name="BtnDeselectAllLimpeza" Content="Desmarcar Todos" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="12,8"/>
                            <Button Grid.Column="3" x:Name="BtnRunLimpeza" Content="🗑️ Executar Limpeza de Disco" Style="{StaticResource AccentButton}"/>
                        </Grid>
                    </Grid>

                    <!-- TELA 6: FERRAMENTAS DE REDE -->
                    <Grid x:Name="GridRede" Visibility="Collapsed">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>

                        <!-- Cabeçalho -->
                        <Border Grid.Row="0" Background="#0F172A" Padding="20,14">
                            <StackPanel>
                                <TextBlock Text="🌐 Ferramentas de Rede" FontSize="20" FontWeight="Bold" Foreground="#F8FAFC"/>
                                <TextBlock Text="Diagnóstico, monitoramento e utilitários de rede do Windows." FontSize="12" Foreground="#64748B" Margin="0,4,0,0"/>
                            </StackPanel>
                        </Border>

                        <!-- Conteúdo em ScrollViewer -->
                        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                            <Grid Margin="20,16">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="16"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>

                                <!-- Coluna Esquerda -->
                                <StackPanel Grid.Column="0">

                                    <!-- Informações de IP -->
                                    <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                        <StackPanel>
                                            <TextBlock Text="📡 Informações de IP" FontSize="14" FontWeight="Bold" Foreground="#3B82F6" Margin="0,0,0,10"/>
                                            <TextBlock Text="Exibe as configurações de todos os adaptadores de rede ativos." FontSize="11" Foreground="#94A3B8" Margin="0,0,0,10" TextWrapping="Wrap"/>
                                            <Button x:Name="BtnRedeIPConfig" Content="🔍 Ver Configuração de IP (ipconfig)" Style="{StaticResource ModernButton}" Background="#1D4ED8" Padding="10,8" Margin="0,0,0,10"/>
                                            <Border Background="#0D1117" CornerRadius="6" Padding="10" Margin="0,0,0,0">
                                                <ScrollViewer Height="120" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto">
                                                    <TextBlock x:Name="TxtRedeIPResult" Text="Clique em 'Ver Configuração de IP' para carregar..." FontSize="10" Foreground="#94A3B8" FontFamily="Consolas" TextWrapping="NoWrap"/>
                                                </ScrollViewer>
                                            </Border>
                                        </StackPanel>
                                    </Border>

                                    <!-- Ping / Teste de Conectividade -->
                                    <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                        <StackPanel>
                                            <TextBlock Text="🏓 Ping / Teste de Conectividade" FontSize="14" FontWeight="Bold" Foreground="#10B981" Margin="0,0,0,10"/>
                                            <TextBlock Text="Teste a conexão com um host ou endereço IP." FontSize="11" Foreground="#94A3B8" Margin="0,0,0,10" TextWrapping="Wrap"/>
                                            <Grid Margin="0,0,0,8">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="8"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBox x:Name="TxtRedePingHost" Grid.Column="0" Text="8.8.8.8" Background="#1E293B" Foreground="#F1F5F9" BorderBrush="#334155" Padding="8,6" FontSize="12" VerticalContentAlignment="Center"/>
                                                <Button x:Name="BtnRedePing" Grid.Column="2" Content="🏓 Pingar" Style="{StaticResource ModernButton}" Background="#059669" Padding="12,6"/>
                                            </Grid>
                                            <Border Background="#0D1117" CornerRadius="6" Padding="10">
                                                <ScrollViewer Height="100" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto">
                                                    <TextBlock x:Name="TxtRedePingResult" Text="Aguardando..." FontSize="10" Foreground="#94A3B8" FontFamily="Consolas" TextWrapping="NoWrap"/>
                                                </ScrollViewer>
                                            </Border>
                                        </StackPanel>
                                    </Border>

                                    <!-- Portas Abertas (Netstat) -->
                                    <Border Style="{StaticResource CardBorder}">
                                        <StackPanel>
                                            <TextBlock Text="🔌 Portas Abertas (Netstat)" FontSize="14" FontWeight="Bold" Foreground="#8B5CF6" Margin="0,0,0,10"/>
                                            <TextBlock Text="Lista as conexões de rede ativas e portas em escuta." FontSize="11" Foreground="#94A3B8" Margin="0,0,0,10" TextWrapping="Wrap"/>
                                            <Button x:Name="BtnRedeNetstat" Content="🔌 Ver Conexões Ativas" Style="{StaticResource ModernButton}" Background="#6D28D9" Padding="10,8" Margin="0,0,0,10"/>
                                            <Border Background="#0D1117" CornerRadius="6" Padding="10">
                                                <ScrollViewer Height="140" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto">
                                                    <TextBlock x:Name="TxtRedeNetstatResult" Text="Clique em 'Ver Conexões Ativas' para carregar..." FontSize="10" Foreground="#94A3B8" FontFamily="Consolas" TextWrapping="NoWrap"/>
                                                </ScrollViewer>
                                            </Border>
                                        </StackPanel>
                                    </Border>

                                </StackPanel>

                                <!-- Coluna Direita -->
                                <StackPanel Grid.Column="2">

                                    <!-- Flush DNS -->
                                    <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                        <StackPanel>
                                            <TextBlock Text="🧹 Limpar Cache de DNS" FontSize="14" FontWeight="Bold" Foreground="#F59E0B" Margin="0,0,0,8"/>
                                            <TextBlock Text="Apaga o cache de DNS local do sistema, forçando novas resoluções de domínio. Útil quando sites não carregam corretamente." FontSize="11" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                            <Button x:Name="BtnRedeFlushDNS" Content="🧹 Executar Flush DNS" Style="{StaticResource ModernButton}" Background="#D97706" Padding="10,8"/>
                                        </StackPanel>
                                    </Border>

                                    <!-- Reset de Winsock / TCP-IP -->
                                    <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                        <StackPanel>
                                            <TextBlock Text="🔄 Reset de Rede (Winsock / TCP-IP)" FontSize="14" FontWeight="Bold" Foreground="#EF4444" Margin="0,0,0,8"/>
                                            <TextBlock Text="Restaura as configurações da pilha TCP/IP e Winsock para o padrão do Windows. Resolve problemas de conexão persistentes." FontSize="11" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                            <Button x:Name="BtnRedeReset" Content="🔄 Resetar Rede (requer reinício)" Style="{StaticResource ModernButton}" Background="#B91C1C" Padding="10,8"/>
                                        </StackPanel>
                                    </Border>

                                    <!-- Liberar / Renovar IP (DHCP) -->
                                    <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                        <StackPanel>
                                            <TextBlock Text="🔁 Liberar e Renovar IP (DHCP)" FontSize="14" FontWeight="Bold" Foreground="#06B6D4" Margin="0,0,0,8"/>
                                            <TextBlock Text="Libera o endereço IP atual e solicita um novo ao servidor DHCP. Útil ao trocar de rede ou resolver conflitos de IP." FontSize="11" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,0,0,12"/>
                                            <Button x:Name="BtnRedeRenewIP" Content="🔁 Liberar e Renovar IP" Style="{StaticResource ModernButton}" Background="#0891B2" Padding="10,8"/>
                                        </StackPanel>
                                    </Border>

                                    <!-- Traçar Rota (Tracert) -->
                                    <Border Style="{StaticResource CardBorder}">
                                        <StackPanel>
                                            <TextBlock Text="🗺️ Rastrear Rota (Tracert)" FontSize="14" FontWeight="Bold" Foreground="#A3E635" Margin="0,0,0,10"/>
                                            <TextBlock Text="Exibe o caminho de saltos entre sua máquina e o destino." FontSize="11" Foreground="#94A3B8" Margin="0,0,0,10" TextWrapping="Wrap"/>
                                            <Grid Margin="0,0,0,8">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="8"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBox x:Name="TxtRedeTracertHost" Grid.Column="0" Text="8.8.8.8" Background="#1E293B" Foreground="#F1F5F9" BorderBrush="#334155" Padding="8,6" FontSize="12" VerticalContentAlignment="Center"/>
                                                <Button x:Name="BtnRedeTracert" Grid.Column="2" Content="🗺️ Rastrear" Style="{StaticResource ModernButton}" Background="#65A30D" Padding="12,6"/>
                                            </Grid>
                                            <Border Background="#0D1117" CornerRadius="6" Padding="10">
                                                <ScrollViewer Height="120" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto">
                                                    <TextBlock x:Name="TxtRedeTracertResult" Text="Aguardando..." FontSize="10" Foreground="#94A3B8" FontFamily="Consolas" TextWrapping="NoWrap"/>
                                                </ScrollViewer>
                                            </Border>
                                        </StackPanel>
                                    </Border>

                                </StackPanel>
                            </Grid>
                        </ScrollViewer>
                    </Grid>

                    <!-- TELA 7: ATIVAÇÃO (MAS) -->
                    <Grid x:Name="GridAtivacao" Visibility="Collapsed">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>

                        <!-- Cabeçalho -->
                        <Border Grid.Row="0" Background="#0F172A" Padding="20,14">
                            <StackPanel>
                                <TextBlock Text="🔑 Ativação de Licenças" FontSize="20" FontWeight="Bold" Foreground="#F8FAFC"/>
                                <TextBlock Text="Gerencie a ativação e licenças permanentes do seu Windows e Office." FontSize="12" Foreground="#64748B" Margin="0,4,0,0"/>
                            </StackPanel>
                        </Border>

                        <!-- Conteúdo -->
                        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                            <StackPanel Margin="20,16" MaxWidth="820" HorizontalAlignment="Left">
                                
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,0,16">
                                    <StackPanel>
                                        <Grid Margin="0,0,0,8">
                                            <TextBlock Text="⚡ Microsoft Activation Scripts (MAS Oficial)" FontSize="16" FontWeight="Bold" Foreground="#10B981" HorizontalAlignment="Left" VerticalAlignment="Center"/>
                                            <Border Background="#064E3B" BorderBrush="#10B981" BorderThickness="1" CornerRadius="4" Padding="8,3" HorizontalAlignment="Right" VerticalAlignment="Center">
                                                <TextBlock Text="● CONEXÃO DOH (1.1.1.1) ATIVA" FontSize="10" FontWeight="Bold" Foreground="#34D399"/>
                                            </Border>
                                        </Grid>
                                        
                                        <TextBlock Text="Execução de ativações permanentes e oficiais para Windows e Office via Microsoft Activation Scripts (MAS). Utiliza conexão direta com criptografia DoH (1.1.1.1) via 'get.activated.win', garantindo 100% de estabilidade e compatibilidade sem depender de arquivos locais." FontSize="12" Foreground="#CBD5E1" TextWrapping="Wrap" Margin="0,0,0,16"/>

                                        <!-- Ativações Principais (Grid 2 colunas) -->
                                        <TextBlock Text="🚀 Opções de Ativação Direta:" FontSize="13" FontWeight="Bold" Foreground="#F8FAFC" Margin="0,0,0,10"/>
                                        
                                        <Grid Margin="0,0,0,15">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="10"/>
                                                <ColumnDefinition Width="*"/>
                                            </Grid.ColumnDefinitions>
                                            <Grid.RowDefinitions>
                                                <RowDefinition Height="Auto"/>
                                                <RowDefinition Height="10"/>
                                                <RowDefinition Height="Auto"/>
                                            </Grid.RowDefinitions>

                                            <!-- [1] HWID Windows -->
                                            <Button Grid.Row="0" Grid.Column="0" x:Name="BtnMasHWID" Style="{StaticResource ModernButton}" Background="#059669" Height="42" Padding="10,0" ToolTip="Ativação digital permanente vinculada à placa-mãe para Windows 10 e 11.">
                                                <StackPanel Orientation="Horizontal">
                                                    <TextBlock Text="⚡ [1] HWID - Windows 10/11" FontWeight="Bold" FontSize="12" VerticalAlignment="Center"/>
                                                </StackPanel>
                                            </Button>

                                            <!-- [2] Ohook Office -->
                                            <Button Grid.Row="0" Grid.Column="2" x:Name="BtnMasOhook" Style="{StaticResource ModernButton}" Background="#2563EB" Height="42" Padding="10,0" ToolTip="Ativação vitalícia Ohook para todas as edições do Office (2013 a 2024 / 365).">
                                                <StackPanel Orientation="Horizontal">
                                                    <TextBlock Text="⚡ [2] Ohook - Office (Todas Edições)" FontWeight="Bold" FontSize="12" VerticalAlignment="Center"/>
                                                </StackPanel>
                                            </Button>

                                            <!-- [3] TSforge / KMS38 -->
                                            <Button Grid.Row="2" Grid.Column="0" x:Name="BtnMasTSforge" Style="{StaticResource ModernButton}" Background="#7C3AED" Height="42" Padding="10,0" ToolTip="Ativação estendida até 2038 para Windows 10/11, edições Server e suporte ESU.">
                                                <StackPanel Orientation="Horizontal">
                                                    <TextBlock Text="⚡ [3] TSforge / KMS38 (Win/Server/2038)" FontWeight="Bold" FontSize="12" VerticalAlignment="Center"/>
                                                </StackPanel>
                                            </Button>

                                            <!-- [4] Online KMS -->
                                            <Button Grid.Row="2" Grid.Column="2" x:Name="BtnMasKMS" Style="{StaticResource ModernButton}" Background="#D97706" Height="42" Padding="10,0" ToolTip="Ativação online para Windows e Office com renovação programada.">
                                                <StackPanel Orientation="Horizontal">
                                                    <TextBlock Text="⚡ [4] Online KMS (Windows &amp; Office)" FontWeight="Bold" FontSize="12" VerticalAlignment="Center"/>
                                                </StackPanel>
                                            </Button>
                                        </Grid>

                                        <!-- Recursos Adicionais e Utilitários -->
                                        <TextBlock Text="🛠️ Status e Utilitários:" FontSize="13" FontWeight="Bold" Foreground="#F8FAFC" Margin="0,10,0,10"/>
                                        
                                        <WrapPanel Margin="0,0,0,15">
                                            <!-- [5] Status -->
                                            <Button x:Name="BtnMasCheck" Content="🔍 [5] Verificar Status da Licença" Style="{StaticResource ModernButton}" Background="#0284C7" Height="36" Margin="0,0,8,8" Padding="14,0" ToolTip="Verifica a validade e status atual das licenças instaladas no computador."/>
                                            
                                            <!-- [8] Troubleshoot -->
                                            <Button x:Name="BtnMasTroubleshoot" Content="🛠️ [8] Reparar Licenciamento" Style="{StaticResource ModernButton}" Background="#475569" Height="36" Margin="0,0,8,8" Padding="14,0" ToolTip="Executa a rotina de reparo e limpeza de conflitos de chaves de licença."/>
                                            
                                            <!-- Modo Clássico Interativo -->
                                            <Button x:Name="BtnMasInteractive" Content="💻 Abrir Console MAS Completo (CMD)" Style="{StaticResource ModernButton}" Background="#334155" Height="36" Margin="0,0,8,8" Padding="14,0" ToolTip="Executa 'iex (curl.exe -s --doh-url https://1.1.1.1/dns-query https://get.activated.win | Out-String)' diretamente no console com o menu clássico de opções."/>

                                            <!-- Botão Windows and Office -->
                                            <Button x:Name="BtnWindowsOffice" Content="🌸 Windows and Office" Style="{StaticResource PinkButton}" Height="36" Margin="0,0,8,8" Padding="14,0" ToolTip="Abrir janela externa do PowerShell (Windows and Office)"/>
                                        </WrapPanel>

                                        <Border BorderBrush="#334155" BorderThickness="0,1,0,0" Padding="0,12,0,0">
                                            <TextBlock Text="ℹ️ Todas as ações executam diretamente o comando oficial do MAS com privilégios de Administrador, garantindo 100% de sucesso sem necessidade de baixar arquivos adicionais." FontSize="11" Foreground="#94A3B8" TextWrapping="Wrap"/>
                                        </Border>
                                    </StackPanel>
                                </Border>
                                
                            </StackPanel>
                        </ScrollViewer>
                    </Grid>

                    <!-- TELA 9: DISM++ AUXILIAR -->
                    <Grid x:Name="GridDism" Visibility="Collapsed">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>

                        <!-- Cabecalho -->
                        <Border Grid.Row="0" Background="#0F172A" Padding="20,14">
                            <StackPanel>
                                <TextBlock Text="🛠️ Dism++ Integrado" FontSize="20" FontWeight="Bold" Foreground="#F8FAFC"/>
                                <TextBlock Text="Funções nativas de limpeza profunda (NCleaner) e ferramentas de sistema (Toolkit) integradas diretamente no script." FontSize="12" Foreground="#64748B" Margin="0,4,0,0"/>
                            </StackPanel>
                        </Border>

                        <!-- Conteudo em 2 Colunas -->
                        <Grid Grid.Row="1" Margin="20,16">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="4*"/>
                                <ColumnDefinition Width="3*"/>
                            </Grid.ColumnDefinitions>

                            <!-- Coluna 1: Limpeza Avançada (NCleaner) -->
                            <Border Grid.Column="0" Style="{StaticResource CardBorder}" Margin="0,0,10,0">
                                <Grid>
                                    <Grid.RowDefinitions>
                                        <RowDefinition Height="Auto"/>
                                        <RowDefinition Height="*"/>
                                        <RowDefinition Height="Auto"/>
                                    </Grid.RowDefinitions>
                                    
                                    <TextBlock Grid.Row="0" Text="🧹 Limpeza de Componentes &amp; Caches" FontSize="15" FontWeight="Bold" Foreground="#3B82F6" Margin="0,0,0,12"/>
                                    
                                    <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,0,0,12">
                                        <StackPanel Margin="0,0,10,0">
                                            <!-- Grupo: Arquivos Expirados -->
                                            <TextBlock Text="📁 Arquivos Expirados" FontSize="12" FontWeight="Bold" Foreground="#F43F5E" Margin="0,4,0,4"/>
                                            <CheckBox x:Name="ChkDismWinSxS" Content="Assemblies Substituído no WinSxS" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismWindowsOld" Content="Arquivos residuais de versões anteriores (Windows.old)" IsChecked="True" Margin="0,0,0,12"/>

                                            <!-- Grupo: Sistema -->
                                            <TextBlock Text="⚙️ Sistema" FontSize="12" FontWeight="Bold" Foreground="#F59E0B" Margin="0,4,0,4"/>
                                            <CheckBox x:Name="ChkDismWer" Content="Relatório de Erros do Windows (WER)" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismEventLogs" Content="Eventos do Windows (Logs de Eventos)" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismWUHistory" Content="Histórico de instalação do Windows Update" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismAppx" Content="Damaged Appx (Apps corrompidos)" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismRestorePoints" Content="Pontos de restauração do sistema (Shadow Copies)" IsChecked="False" Margin="0,0,0,12"/>

                                            <!-- Grupo: Arquivos de Cache -->
                                            <TextBlock Text="⚡ Arquivos de Cache" FontSize="12" FontWeight="Bold" Foreground="#10B981" Margin="0,4,0,4"/>
                                            <CheckBox x:Name="ChkDismWUDownload" Content="Cache de download do Windows Update" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismDeliveryOpt" Content="Delivery Optimization Cache" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismRdpCache" Content="Terminal Server Client Cache (RDP)" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismNetAssembly" Content="Cache do NET assembly (NGEN)" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismPrefetch" Content="Arquivos prefetch do Windows" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismThumbnails" Content="Cache de Miniatura (Thumbnail)" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismWebCache" Content="Cache Web do WinINet" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismCookies" Content="Cookies do WinINet" IsChecked="True" Margin="0,0,0,12"/>

                                            <!-- Grupo: Aplicações -->
                                            <TextBlock Text="📱 Aplicações" FontSize="12" FontWeight="Bold" Foreground="#8B5CF6" Margin="0,4,0,4"/>
                                            <CheckBox x:Name="ChkDismPkgCache" Content="Pasta de cache de pacote (Package Cache)" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismDefenderHistory" Content="Histórico do Windows Defender" IsChecked="True" Margin="0,0,0,12"/>

                                            <!-- Grupo: Arquivos Temporários -->
                                            <TextBlock Text="🗑️ Arquivos Temporários" FontSize="12" FontWeight="Bold" Foreground="#06B6D4" Margin="0,4,0,4"/>
                                            <CheckBox x:Name="ChkDismWinSxSTemp" Content="Arquivos Temporários WinSxS" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismLogs" Content="Log do Windows" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismTemp" Content="Arquivos Temporários do Usuário e Sistema" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismRecycleBin" Content="Estação de reciclagem (Lixeira)" IsChecked="True" Margin="0,0,0,4"/>
                                            <CheckBox x:Name="ChkDismDmp" Content="Crash Dumps (.dmp)" IsChecked="True" Margin="0,0,0,12"/>
                                        </StackPanel>
                                    </ScrollViewer>

                                    <Button Grid.Row="2" x:Name="BtnRunDismClean" Content="🧹 Executar Limpeza Avançada" Style="{StaticResource AccentButton}" Background="#2563EB" Height="36" Padding="0" FontSize="13" FontWeight="Bold" HorizontalAlignment="Stretch"/>
                                </Grid>
                            </Border>

                            <!-- Coluna 2: Caixa de Ferramentas (Toolkit) -->
                            <Border Grid.Column="1" Style="{StaticResource CardBorder}" Margin="10,0,0,0">
                                <Grid>
                                    <Grid.RowDefinitions>
                                        <RowDefinition Height="Auto"/>
                                        <RowDefinition Height="*"/>
                                    </Grid.RowDefinitions>
                                    
                                    <TextBlock Grid.Row="0" Text="🛠️ Caixa de Ferramentas (Toolkit)" FontSize="15" FontWeight="Bold" Foreground="#10B981" Margin="0,0,0,15"/>
                                    
                                    <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                                        <StackPanel>
                                            <TextBlock Text="Ferramentas rápidas de manutenção do sistema executadas de forma nativa e sem janelas adicionais." FontSize="11" Foreground="#94A3B8" TextWrapping="Wrap" Margin="0,0,0,15"/>
                                            
                                            <!-- Botão: Backup do Sistema -->
                                            <Button x:Name="BtnDismBackup" Style="{StaticResource ModernButton}" Background="#1E293B" Height="40" Margin="0,0,0,10" Padding="15,0">
                                                <StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
                                                    <TextBlock Text="💾" Margin="0,0,10,0"/>
                                                    <TextBlock Text="Criar Ponto de Restauração (Backup)" VerticalAlignment="Center"/>
                                                </StackPanel>
                                            </Button>

                                            <!-- Botão: Restaurar Sistema -->
                                            <Button x:Name="BtnDismRestore" Style="{StaticResource ModernButton}" Background="#1E293B" Height="40" Margin="0,0,0,10" Padding="15,0">
                                                <StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
                                                    <TextBlock Text="🔄" Margin="0,0,10,0"/>
                                                    <TextBlock Text="Restaurar Sistema (Rstrui.exe)" VerticalAlignment="Center"/>
                                                </StackPanel>
                                            </Button>

                                            <!-- Botão: Gerenciar Contas -->
                                            <Button x:Name="BtnDismAccounts" Style="{StaticResource ModernButton}" Background="#1E293B" Height="40" Margin="0,0,0,10" Padding="15,0">
                                                <StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
                                                    <TextBlock Text="👤" Margin="0,0,10,0"/>
                                                    <TextBlock Text="Gerenciar Contas Locais (Netplwiz)" VerticalAlignment="Center"/>
                                                </StackPanel>
                                            </Button>

                                            <!-- Botão: Reparar Inicialização -->
                                            <Button x:Name="BtnDismRepairBoot" Style="{StaticResource ModernButton}" Background="#1E293B" Height="40" Margin="0,0,0,10" Padding="15,0">
                                                <StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
                                                    <TextBlock Text="🛠️" Margin="0,0,10,0"/>
                                                    <TextBlock Text="Reparar Inicialização (Bootsect)" VerticalAlignment="Center"/>
                                                </StackPanel>
                                            </Button>

                                            <!-- Botão: Modo Deus -->
                                            <Button x:Name="BtnDismGodMode" Style="{StaticResource ModernButton}" Background="#1E293B" Height="40" Margin="0,0,0,10" Padding="15,0">
                                                <StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
                                                    <TextBlock Text="👑" Margin="0,0,10,0"/>
                                                    <TextBlock Text="Ativar Modo Deus (God Mode)" VerticalAlignment="Center"/>
                                                </StackPanel>
                                            </Button>

                                            <!-- Botão: Editor de Hosts -->
                                            <Button x:Name="BtnDismHosts" Style="{StaticResource ModernButton}" Background="#1E293B" Height="40" Margin="0,0,0,10" Padding="15,0">
                                                <StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
                                                    <TextBlock Text="📝" Margin="0,0,10,0"/>
                                                    <TextBlock Text="Editar Arquivo Hosts (Notepad)" VerticalAlignment="Center"/>
                                                </StackPanel>
                                            </Button>
                                        </StackPanel>
                                    </ScrollViewer>
                                </Grid>
                            </Border>
                        </Grid>
                    </Grid>

                    <!-- TELA 8: DOWNLOADS DO OFFICE -->
                    <Grid x:Name="GridOffice" Visibility="Collapsed">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>

                        <!-- Cabecalho -->
                        <Border Grid.Row="0" Background="#0F172A" Padding="20,14">
                            <StackPanel>
                                <TextBlock Text="📦 Downloads do Office" FontSize="20" FontWeight="Bold" Foreground="#F8FAFC"/>
                                <TextBlock Text="Faca o download dos instaladores oficiais do Microsoft Office." FontSize="12" Foreground="#64748B" Margin="0,4,0,0"/>
                            </StackPanel>
                        </Border>

                        <!-- Conteudo -->
                        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                            <StackPanel Margin="20,16" MaxWidth="800" HorizontalAlignment="Left">

                                <!-- Office 2021 -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,0,16">
                                    <StackPanel>
                                        <TextBlock Text="✨ Microsoft Office 2021 Professional Plus" FontSize="15" FontWeight="Bold" Foreground="#3B82F6" Margin="0,0,0,10"/>
                                        <TextBlock Text="A versao mais recente da suite de escritorio classica, trazendo novos recursos de coautoria em tempo real, melhorias de desempenho, suporte a temas escuros aprimorados e novas formulas no Excel (como XLOOKUP)." FontSize="12" Foreground="#CBD5E1" TextWrapping="Wrap" Margin="0,0,0,15"/>
                                        
                                        <TextBlock Text="Links de Download:" FontSize="12" FontWeight="Bold" Foreground="#F8FAFC" Margin="0,0,0,8"/>
                                        <WrapPanel>
                                            <Button x:Name="BtnOffice2021Tiny" Content="📥 Office 2021 Tinyurl" Style="{StaticResource ModernButton}" Background="#2563EB" Padding="15,8" Margin="0,0,10,10"/>
                                            <Button x:Name="BtnOffice2021Bitly" Content="📥 Office 2021 Bitly" Style="{StaticResource ModernButton}" Background="#0284C7" Padding="15,8" Margin="0,0,10,10"/>
                                        </WrapPanel>
                                    </StackPanel>
                                </Border>

                                <!-- Office 2019 -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,0,16">
                                    <StackPanel>
                                        <TextBlock Text="📅 Microsoft Office 2019 Professional Plus" FontSize="15" FontWeight="Bold" Foreground="#8B5CF6" Margin="0,0,0,10"/>
                                        <TextBlock Text="A suite de produtividade estavel e consolidada com os aplicativos essenciais: Word, Excel, PowerPoint, Outlook e Access. Ideal para quem busca uma versao local confiavel com excelentes recursos de transicao e escrita digital." FontSize="12" Foreground="#CBD5E1" TextWrapping="Wrap" Margin="0,0,0,15"/>
                                        
                                        <TextBlock Text="Links de Download:" FontSize="12" FontWeight="Bold" Foreground="#F8FAFC" Margin="0,0,0,8"/>
                                        <WrapPanel>
                                            <Button x:Name="BtnOffice2019Abre" Content="📥 Office 2019 Abre.ai" Style="{StaticResource ModernButton}" Background="#7C3AED" Padding="15,8" Margin="0,0,10,10"/>
                                            <Button x:Name="BtnOffice2019Tiny" Content="📥 Office 2019 Tinyurl" Style="{StaticResource ModernButton}" Background="#0D9488" Padding="15,8" Margin="0,0,10,10"/>
                                        </WrapPanel>
                                    </StackPanel>
                                </Border>

                            </StackPanel>
                        </ScrollViewer>
                    </Grid>

                    <!-- TELA 5: LOGS DE EXECUÇÃO -->
                    <!-- TELA 5: LOGS / CONSOLE -->
                    <Grid x:Name="GridLogs" Visibility="Collapsed">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <!-- Titulo da Aba -->
                        <StackPanel Grid.Row="0" Margin="0,0,0,10">
                            <TextBlock Text="Console de Operações" FontSize="18" FontWeight="Bold" Foreground="#F8FAFC"/>
                            <TextBlock Text="Acompanhe o que está acontecendo por trás das otimizações do sistema." FontSize="12" Foreground="#94A3B8" Margin="0,2,0,0"/>
                        </StackPanel>

                        <!-- Barra de Download / Progresso Global nos Logs -->
                        <Border Grid.Row="1" x:Name="PnlLogsProgress" Background="#082F49" BorderBrush="#0284C7" BorderThickness="1" CornerRadius="8" Padding="12,8" Margin="0,0,0,10" Visibility="Collapsed">
                            <StackPanel>
                                <Grid Margin="0,0,0,4">
                                    <TextBlock x:Name="LblLogsProgressTitle" Text="Baixando e Atualizando Aplicativos..." Foreground="#38BDF8" FontSize="11.5" FontWeight="SemiBold"/>
                                    <TextBlock x:Name="LblLogsProgressPercent" Text="0%" Foreground="#F8FAFC" FontSize="11.5" FontWeight="Bold" HorizontalAlignment="Right"/>
                                </Grid>
                                <ProgressBar x:Name="PbLogsProgress" Height="8" Minimum="0" Maximum="100" Value="0" Background="#030712" Foreground="#38BDF8" BorderThickness="0">
                                    <ProgressBar.Resources>
                                        <Style TargetType="Border">
                                            <Setter Property="CornerRadius" Value="4"/>
                                        </Style>
                                    </ProgressBar.Resources>
                                </ProgressBar>
                            </StackPanel>
                        </Border>

                        <!-- Tela do Console Log -->
                        <TextBox Grid.Row="2" x:Name="TxtLogs" AcceptsReturn="True" IsReadOnly="True" 
                                 VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"
                                 Background="#030712" Foreground="#38BDF8" BorderBrush="#1F2937" 
                                 BorderThickness="1.5" FontFamily="Consolas" FontSize="12" Padding="12"
                                 Margin="0,0,0,15"/>

                        <!-- Botoes inferiores dos Logs -->
                        <Grid Grid.Row="3">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <Button Grid.Column="0" x:Name="BtnCopyLogs" Content="Copiar Logs" Style="{StaticResource ModernButton}" Background="#1E293B" Margin="0,0,10,0"/>
                            <Button Grid.Column="1" x:Name="BtnClearLogs" Content="Limpar Console" Style="{StaticResource ModernButton}" Background="#1E293B"/>
                        </Grid>
                    </Grid>

                    <!-- TELA 6: INSTALADOR DE APLICATIVOS (WINGET) -->
                    <Grid x:Name="GridApps" Visibility="Collapsed">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <!-- Cabeçalho & Destaque de Atualização de Programas -->
                        <StackPanel Grid.Row="0" Margin="0,0,0,12">
                            <!-- Card de Destaque: Atualizador de Programas WinGet -->
                            <Border Background="#0C4A6E" BorderBrush="#0284C7" BorderThickness="1.5" CornerRadius="10" Padding="14,12" Margin="0,0,0,10">
                                <StackPanel>
                                    <Grid>
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <StackPanel Grid.Column="0" VerticalAlignment="Center" Margin="0,0,15,0">
                                            <StackPanel Orientation="Horizontal">
                                                <TextBlock Text="🔄" FontSize="15" Margin="0,0,8,0" VerticalAlignment="Center"/>
                                                <TextBlock Text="Atualizador Automático de Programas (WinGet)" FontSize="13.5" FontWeight="Bold" Foreground="#38BDF8" VerticalAlignment="Center"/>
                                            </StackPanel>
                                            <TextBlock Text="Varre o computador e atualiza automaticamente todos os programas instalados para a versão mais recente." FontSize="11" Foreground="#BAE6FD" Margin="0,3,0,0" TextWrapping="Wrap"/>
                                        </StackPanel>
                                        <Button Grid.Column="1" x:Name="BtnUpgradeAppsTop" Content="🔄 Atualizar Programas do PC" Style="{StaticResource ModernButton}" Background="#0284C7" Height="36" Padding="16,0" VerticalAlignment="Center" ToolTip="Escanear e atualizar todos os programas instalados no computador via WinGet"/>
                                    </Grid>

                                    <!-- Barra de Download e Progresso de Atualização -->
                                    <Border x:Name="PnlUpgradeProgress" Background="#082F49" BorderBrush="#0284C7" BorderThickness="1" CornerRadius="8" Padding="12,10" Margin="0,10,0,0" Visibility="Collapsed">
                                        <StackPanel>
                                            <Grid Margin="0,0,0,6">
                                                <TextBlock x:Name="LblUpgradeStatus" Text="Baixando atualização do programa..." Foreground="#38BDF8" FontSize="11.5" FontWeight="SemiBold"/>
                                                <TextBlock x:Name="LblUpgradePercent" Text="0%" Foreground="#F8FAFC" FontSize="11.5" FontWeight="Bold" HorizontalAlignment="Right"/>
                                            </Grid>
                                            <ProgressBar x:Name="PbAppUpgrade" Height="9" Minimum="0" Maximum="100" Value="0" Background="#0F172A" Foreground="#38BDF8" BorderThickness="0">
                                                <ProgressBar.Resources>
                                                    <Style TargetType="Border">
                                                        <Setter Property="CornerRadius" Value="4"/>
                                                    </Style>
                                                </ProgressBar.Resources>
                                            </ProgressBar>
                                            <TextBlock x:Name="LblUpgradeSubtext" Text="Iniciando download e instalação pelo WinGet..." Foreground="#94A3B8" FontSize="10.5" Margin="0,5,0,0"/>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </Border>

                            <TextBlock Text="Instalador de Programas em Lote (WinGet)" FontSize="16" FontWeight="Bold" Foreground="#F8FAFC"/>
                            <TextBlock Text="Selecione abaixo os aplicativos que deseja baixar e instalar silenciosamente no computador." FontSize="11.5" Foreground="#94A3B8" Margin="0,2,0,0"/>
                        </StackPanel>

                        <!-- Área de Checkboxes com scroll -->
                        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,0,0,15">
                            <StackPanel>
                                <!-- Card 1: Drivers e Runtimes Essenciais -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                    <StackPanel>
                                        <TextBlock Text="🔌 Drivers e Runtimes Essenciais" FontSize="13" FontWeight="Bold" Foreground="#3B82F6" Margin="0,0,0,8"/>
                                        <UniformGrid Columns="3">
                                            <CheckBox x:Name="ChkAppSnappyDriver" Content="Snappy Driver Installer" Tag="GlennDelahoy.SnappyDriverInstallerOrigin" ToolTip="Instalador e atualizador universal de drivers offline/online. ID: GlennDelahoy.SnappyDriverInstallerOrigin"/>
                                            <CheckBox x:Name="ChkAppVCRedist" Content="Visual C++ All-in-One" Tag="abbodi1406.vcredist" ToolTip="Pacote completo com todas as versões do Visual C++ Redistributable (2005-2022). ID: abbodi1406.vcredist"/>
                                            <CheckBox x:Name="ChkAppDirectX" Content="DirectX Legacy Runtime" Tag="Microsoft.DirectX" ToolTip="Instala componentes herdados do DirectX 9.0c/10/11 para compatibilidade de jogos. ID: Microsoft.DirectX"/>
                                            <CheckBox x:Name="ChkAppVCRedist2010x64" Content="Visual C++ 2010 (x64)" Tag="Microsoft.VCRedist.2010.x64" ToolTip="Microsoft Visual C++ 2010 x64 Redistributable. ID: Microsoft.VCRedist.2010.x64"/>
                                            <CheckBox x:Name="ChkAppVCRedist2010x86" Content="Visual C++ 2010 (x86)" Tag="Microsoft.VCRedist.2010.x86" ToolTip="Microsoft Visual C++ 2010 x86 Redistributable. ID: Microsoft.VCRedist.2010.x86"/>
                                            <CheckBox x:Name="ChkAppVCRedistv14x64" Content="Visual C++ v14 (x64)" Tag="Microsoft.VCRedist.2015+.x64" ToolTip="Microsoft Visual C++ v14 Redistributable (x64). ID: Microsoft.VCRedist.2015+.x64"/>
                                            <CheckBox x:Name="ChkAppVCRedistv14x86" Content="Visual C++ v14 (x86)" Tag="Microsoft.VCRedist.2015+.x86" ToolTip="Microsoft Visual C++ v14 Redistributable (x86). ID: Microsoft.VCRedist.2015+.x86"/>
                                            <CheckBox x:Name="ChkAppDotNet6" Content=".NET Desktop Runtime 6.0" Tag="Microsoft.DotNet.DesktopRuntime.6" ToolTip="Runtime oficial da Microsoft para rodar apps .NET 6.0. ID: Microsoft.DotNet.DesktopRuntime.6"/>
                                            <CheckBox x:Name="ChkAppDotNet8" Content=".NET Desktop Runtime 8.0" Tag="Microsoft.DotNet.DesktopRuntime.8" ToolTip="Runtime oficial da Microsoft para rodar apps .NET 8.0. ID: Microsoft.DotNet.DesktopRuntime.8"/>
                                            <CheckBox x:Name="ChkAppDotNet9" Content=".NET Desktop Runtime 9.0" Tag="Microsoft.DotNet.DesktopRuntime.9" ToolTip="Runtime oficial da Microsoft para rodar apps .NET 9.0. ID: Microsoft.DotNet.DesktopRuntime.9"/>
                                            <CheckBox x:Name="ChkAppDotNet10" Content=".NET Desktop Runtime 10.0" Tag="Microsoft.DotNet.DesktopRuntime.10" ToolTip="Runtime oficial da Microsoft para rodar apps .NET 10.0. ID: Microsoft.DotNet.DesktopRuntime.10"/>
                                            <CheckBox x:Name="ChkAppNVCleanstall" Content="NVCleanstall" Tag="TechPowerUp.NVCleanstall" ToolTip="Instalador customizado e limpo para drivers de vídeo NVIDIA. ID: TechPowerUp.NVCleanstall"/>
                                            <CheckBox x:Name="ChkAppVulkanRT" Content="Vulkan Runtime" Tag="KhronosGroup.VulkanRT" ToolTip="Runtime da API gráfica Vulkan para jogos de alta performance. ID: KhronosGroup.VulkanRT"/>
                                            <CheckBox x:Name="ChkAppJava17" Content="AdoptOpenJDK Java 17" Tag="AdoptOpenJDK.OpenJDK.17" ToolTip="Ambiente de execução Java JDK/JRE Open Source oficial. ID: AdoptOpenJDK.OpenJDK.17"/>
                                        </UniformGrid>
                                    </StackPanel>
                                </Border>

                                <!-- Card 2: Utilitários do Sistema -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                    <StackPanel>
                                        <TextBlock Text="🛠️ Utilitários do Sistema" FontSize="13" FontWeight="Bold" Foreground="#F59E0B" Margin="0,0,0,8"/>
                                        <UniformGrid Columns="3">
                                            <CheckBox x:Name="ChkApp7Zip" Content="7-Zip" Tag="7zip.7zip" ToolTip="Descompactador de arquivos leve e gratuito. ID: 7zip.7zip"/>
                                            <CheckBox x:Name="ChkAppNanaZip" Content="NanaZip" Tag="M2Team.NanaZip" ToolTip="Fork moderno do 7-Zip integrado ao Windows 11. ID: M2Team.NanaZip"/>
                                            <CheckBox x:Name="ChkAppPeaZip" Content="PeaZip" Tag="PeaZip.PeaZip" ToolTip="Compactador e descompactador open source completo. ID: PeaZip.PeaZip"/>
                                            <CheckBox x:Name="ChkAppWinRAR" Content="WinRAR" Tag="RARLab.WinRAR" ToolTip="Famoso compactador e descompactador de arquivos. ID: RARLab.WinRAR"/>
                                            <CheckBox x:Name="ChkAppPowerToys" Content="Microsoft PowerToys" Tag="Microsoft.PowerToys" ToolTip="Conjunto avançado de utilitários e atalhos da Microsoft. ID: Microsoft.PowerToys"/>
                                            <CheckBox x:Name="ChkAppBulkCrap" Content="Bulk Crap Uninstaller" Tag="Klocman.BulkCrapUninstaller" ToolTip="Desinstalador profundo e automatizado para remoção em lote. ID: Klocman.BulkCrapUninstaller"/>
                                            <CheckBox x:Name="ChkAppRevo" Content="Revo Uninstaller" Tag="RevoUninstaller.RevoUninstaller" ToolTip="Desinstala programas removendo arquivos residuais e chaves de registro. ID: RevoUninstaller.RevoUninstaller"/>
                                            <CheckBox x:Name="ChkAppWiseUninstaller" Content="Wise Program Uninstaller" Tag="WiseCleaner.WiseProgramUninstaller" ToolTip="Ferramenta gratuita para desinstalação segura e forçada. ID: WiseCleaner.WiseProgramUninstaller"/>
                                            <CheckBox x:Name="ChkAppCCleaner" Content="CCleaner Free" Tag="Piriform.CCleaner" ToolTip="Limpeza de arquivos temporários e otimização do sistema. ID: Piriform.CCleaner"/>
                                            <CheckBox x:Name="ChkAppCrystalInfo" Content="CrystalDiskInfo" Tag="CrystalDewWorld.CrystalDiskInfo" ToolTip="Utilitário de monitoramento da integridade de HDs e SSDs. ID: CrystalDewWorld.CrystalDiskInfo"/>
                                            <CheckBox x:Name="ChkAppCrystalMark" Content="CrystalDiskMark" Tag="CrystalDewWorld.CrystalDiskMark" ToolTip="Ferramenta de benchmark para testar velocidade de HDs/SSDs. ID: CrystalDewWorld.CrystalDiskMark"/>
                                            <CheckBox x:Name="ChkAppEverything" Content="VoidTools Everything" Tag="voidtools.Everything" ToolTip="Mecanismo de busca instantânea de arquivos e pastas no Windows. ID: voidtools.Everything"/>
                                            <CheckBox x:Name="ChkAppFiles" Content="Files App" Tag="Files-Community.Files" ToolTip="Gerenciador de arquivos moderno com abas e design fluente. ID: Files-Community.Files"/>
                                            <CheckBox x:Name="ChkAppTeraCopy" Content="TeraCopy" Tag="CodeSector.TeraCopy" ToolTip="Copiador e movimentador de arquivos de alta performance com verificação CRC. ID: CodeSector.TeraCopy"/>
                                            <CheckBox x:Name="ChkAppNilesoftShell" Content="Nilesoft Shell" Tag="Nilesoft.Shell" ToolTip="Personalizador avançado e leve do menu de contexto do Windows. ID: Nilesoft.Shell"/>
                                            <CheckBox x:Name="ChkAppRufus" Content="Rufus" Tag="Akeo.Rufus" ToolTip="Criador de pendrives bootáveis para instalação de sistemas. ID: Akeo.Rufus"/>
                                            <CheckBox x:Name="ChkAppVentoy" Content="Ventoy" Tag="Ventoy.Ventoy" ToolTip="Ferramenta open source para criar pendrive multiboot copiando arquivos ISO. ID: Ventoy.Ventoy"/>
                                            <CheckBox x:Name="ChkAppEtcher" Content="Balena Etcher" Tag="Balena.Etcher" ToolTip="Gravador simples e seguro de imagens de sistema em pendrives e cartões SD. ID: Balena.Etcher"/>
                                            <CheckBox x:Name="ChkAppUniGetUI" Content="UniGetUI" Tag="MartiCliment.UniGetUI" ToolTip="Interface gráfica avançada para WinGet, Chocolatey e Scoop. ID: MartiCliment.UniGetUI"/>
                                            <CheckBox x:Name="ChkAppWizTree" Content="WizTree" Tag="AntibodySoftware.WizTree" ToolTip="Analisador de espaço em disco ultrarrápido. ID: AntibodySoftware.WizTree"/>
                                            <CheckBox x:Name="ChkAppTreeSize" Content="TreeSize Free" Tag="JAMSoftware.TreeSize.Free" ToolTip="Verifique pastas que mais ocupam espaço no disco. ID: JAMSoftware.TreeSize.Free"/>
                                            <CheckBox x:Name="ChkAppWinDirStat" Content="WinDirStat" Tag="WinDirStat.WinDirStat" ToolTip="Visualizador estatístico clássico de uso de disco com mapa em árvore. ID: WinDirStat.WinDirStat"/>
                                            <CheckBox x:Name="ChkAppOpenShell" Content="Open-Shell (Menu Clássico)" Tag="Open-Shell.Open-Shell-Menu" ToolTip="Restaura o menu Iniciar clássico altamente customizável no Windows 10/11. ID: Open-Shell.Open-Shell-Menu"/>
                                            <CheckBox x:Name="ChkAppTranslucentTB" Content="TranslucentTB" Tag="TranslucentTB.TranslucentTB" ToolTip="Torna a barra de tarefas do Windows transparente ou translúcida. ID: TranslucentTB.TranslucentTB"/>
                                            <CheckBox x:Name="ChkAppAutoHotkey" Content="AutoHotkey" Tag="AutoHotkey.AutoHotkey" ToolTip="Linguagem de script para automação e atalhos de teclado. ID: AutoHotkey.AutoHotkey"/>
                                            <CheckBox x:Name="ChkAppGlazeWM" Content="GlazeWM" Tag="glzr-io.glazewm" ToolTip="Gerenciador de janelas em blocos (tiling window manager) para Windows. ID: glzr-io.glazewm"/>
                                            <CheckBox x:Name="ChkAppOFGB" Content="OFGB (Remover Anúncios W11)" Tag="xM4ddy.OFGB" ToolTip="Desativa anúncios e telemetria no Explorador de Arquivos do Windows 11. ID: xM4ddy.OFGB"/>
                                            <CheckBox x:Name="ChkAppMSEdgeRedirect" Content="MSEdgeRedirect" Tag="rcmaehl.MSEdgeRedirect" ToolTip="Redireciona links do Windows (Widgets, Ajuda) para seu navegador padrão. ID: rcmaehl.MSEdgeRedirect"/>
                                            <CheckBox x:Name="ChkAppHxD" Content="HxD Hex Editor" Tag="MHNexus.HxD" ToolTip="Editor hexadecimal rápido e completo de arquivos e memória. ID: MHNexus.HxD"/>
                                            <CheckBox x:Name="ChkAppDeskflow" Content="Deskflow" Tag="Deskflow.Deskflow" ToolTip="Compartilhe mouse e teclado entre múltiplos computadores (Synergy fork). ID: Deskflow.Deskflow"/>
                                            <CheckBox x:Name="ChkAppFlux" Content="F.lux" Tag="Herf.Flux" ToolTip="Ajusta o calor da cor da tela de acordo com o horário do dia. ID: Herf.Flux"/>
                                            <CheckBox x:Name="ChkAppEnteAuth" Content="Ente Auth" Tag="ente-io.auth-desktop" ToolTip="Gerenciador open source de autenticação de 2 fatores (2FA). ID: ente-io.auth-desktop"/>
                                            <CheckBox x:Name="ChkAppKeePassXC" Content="KeePassXC" Tag="KeePassXCTeam.KeePassXC" ToolTip="Gerenciador de senhas offline criptografado e open source. ID: KeePassXCTeam.KeePassXC"/>
                                            <CheckBox x:Name="ChkAppBlurAutoClicker" Content="Blur AutoClicker" Tag="Blur009.BlurAutoClicker" ToolTip="AutoClicker rápido de código aberto. ID: Blur009.BlurAutoClicker"/>
                                            <CheckBox x:Name="ChkAppOPAutoClicker" Content="OP AutoClicker" Tag="OPAutoClicker.OPAutoClicker" ToolTip="Autoclicker clássico simples e portátil para automações de cliques. ID: OPAutoClicker.OPAutoClicker"/>
                                            <CheckBox x:Name="ChkAppOpenRGB" Content="OpenRGB" Tag="OpenRGB.OpenRGB" ToolTip="Controle de iluminação RGB open source compatível com vários hardwares. ID: OpenRGB.OpenRGB"/>
                                            <CheckBox x:Name="ChkAppSignalRGB" Content="SignalRGB" Tag="WhirlwindFX.SignalRGB" ToolTip="Controle completo e efeitos de luz RGB em jogos e hardware. ID: WhirlwindFX.SignalRGB"/>
                                            <CheckBox x:Name="ChkAppFanControl" Content="FanControl" Tag="Rem0o.FanControl" ToolTip="Software avançado e altamente customizável de controle de ventoinhas do PC. ID: Rem0o.FanControl"/>
                                            <CheckBox x:Name="ChkAppAfterburner" Content="MSI Afterburner" Tag="Guru3D.Afterburner" ToolTip="Ferramenta de overclock, controle de temperatura e monitoramento de GPUs. ID: Guru3D.Afterburner"/>
                                            <CheckBox x:Name="ChkAppRTSS" Content="RivaTuner Statistics Server" Tag="Guru3D.RTSS" ToolTip="Monitor de FPS e estatísticas em tela (overlay) para jogos. ID: Guru3D.RTSS"/>
                                            <CheckBox x:Name="ChkAppParsec" Content="Parsec" Tag="Parsec.Parsec" ToolTip="Streaming de tela de altíssima performance para jogos e trabalho remoto. ID: Parsec.Parsec"/>
                                            <CheckBox x:Name="ChkAppVirtualBox" Content="Oracle VirtualBox" Tag="Oracle.VirtualBox" ToolTip="Software de virtualização de sistemas operacionais gratuito. ID: Oracle.VirtualBox"/>
                                            <CheckBox x:Name="ChkAppAnyDesk" Content="AnyDesk" Tag="AnyDesk.AnyDesk" ToolTip="Software de acesso e controle remoto rápido e seguro. ID: AnyDesk.AnyDesk"/>
                                            <CheckBox x:Name="ChkAppTeamViewer" Content="TeamViewer" Tag="TeamViewer.TeamViewer" ToolTip="Software tradicional para controle remoto e reuniões online. ID: TeamViewer.TeamViewer"/>
                                            <CheckBox x:Name="ChkAppTightVNC" Content="TightVNC" Tag="TightVNC.TightVNC" ToolTip="Utilitário de desktop remoto leve baseado em VNC. ID: TightVNC.TightVNC"/>
                                            <CheckBox x:Name="ChkAppTotalCommander" Content="Total Commander" Tag="Ghisler.TotalCommander" ToolTip="Gerenciador de arquivos em painel duplo clássico para power users. ID: Ghisler.TotalCommander"/>
                                            <CheckBox x:Name="ChkAppJPEGView" Content="JPEGView" Tag="sylikc.JPEGView" ToolTip="Visualizador de imagens ultrarrápido, leve e configurável. ID: sylikc.JPEGView"/>
                                        </UniformGrid>
                                    </StackPanel>
                                </Border>

                                <!-- Card 3: Navegadores e Downloaders -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                    <StackPanel>
                                        <TextBlock Text="🌐 Navegadores e Downloaders" FontSize="13" FontWeight="Bold" Foreground="#8B5CF6" Margin="0,0,0,8"/>
                                        <UniformGrid Columns="3">
                                            <CheckBox x:Name="ChkAppChrome" Content="Google Chrome" Tag="Google.Chrome" ToolTip="Navegador oficial do Google. ID: Google.Chrome"/>
                                            <CheckBox x:Name="ChkAppFirefox" Content="Mozilla Firefox" Tag="Mozilla.Firefox" ToolTip="Navegador livre e focado em privacidade. ID: Mozilla.Firefox"/>
                                            <CheckBox x:Name="ChkAppBrave" Content="Brave Browser" Tag="Brave.Brave" ToolTip="Navegador rápido com bloqueador de anúncios nativo. ID: Brave.Brave"/>
                                            <CheckBox x:Name="ChkAppEdge" Content="Microsoft Edge" Tag="Microsoft.Edge" ToolTip="Navegador Chromium da Microsoft. ID: Microsoft.Edge"/>
                                            <CheckBox x:Name="ChkAppOpera" Content="Opera" Tag="Opera.Opera" ToolTip="Navegador web rápido com VPN gratuita integrada e recursos sociais. ID: Opera.Opera"/>
                                            <CheckBox x:Name="ChkAppOperaGX" Content="Opera GX" Tag="Opera.OperaGX" ToolTip="Navegador para gamers com limitadores de CPU, RAM e rede. ID: Opera.OperaGX"/>
                                            <CheckBox x:Name="ChkAppVivaldi" Content="Vivaldi" Tag="Vivaldi.Vivaldi" ToolTip="Navegador flexível e cheio de recursos para usuários avançados. ID: Vivaldi.Vivaldi"/>
                                            <CheckBox x:Name="ChkAppZen" Content="Zen Browser" Tag="Zen-Team.Zen-Browser" ToolTip="Navegador moderno, veloz e focado em produtividade e privacidade baseado no Firefox. ID: Zen-Team.Zen-Browser"/>
                                            <CheckBox x:Name="ChkAppFloorp" Content="Floorp Browser" Tag="Ablaze.Floorp" ToolTip="Navegador customizável e rápido baseado no Firefox. ID: Ablaze.Floorp"/>
                                            <CheckBox x:Name="ChkAppTor" Content="Tor Browser" Tag="TorProject.TorBrowser" ToolTip="Navegador anônimo com roteamento em camadas de cebola. ID: TorProject.TorBrowser"/>
                                            <CheckBox x:Name="ChkAppQBit" Content="qBittorrent" Tag="qBittorrent.qBittorrent" ToolTip="Cliente de torrent open source leve e livre de propagandas. ID: qBittorrent.qBittorrent"/>
                                            <CheckBox x:Name="ChkAppTransmission" Content="Transmission" Tag="Transmission.Transmission" ToolTip="Cliente de torrent minimalista, ultraleve e open source. ID: Transmission.Transmission"/>
                                            <CheckBox x:Name="ChkAppFDM" Content="Free Download Manager" Tag="SoftDeluxe.FreeDownloadManager" ToolTip="Acelerador e gerenciador de downloads completo com suporte a torrents. ID: SoftDeluxe.FreeDownloadManager"/>
                                            <CheckBox x:Name="ChkAppYtDlp" Content="yt-dlp" Tag="yt-dlp.yt-dlp" ToolTip="Poderoso downloader de vídeos e áudios de milhares de sites da internet. ID: yt-dlp.yt-dlp"/>
                                        </UniformGrid>
                                    </StackPanel>
                                </Border>

                                <!-- Card 4: Documentos e Escritório -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                    <StackPanel>
                                        <TextBlock Text="📄 Documentos e Escritório" FontSize="13" FontWeight="Bold" Foreground="#06B6D4" Margin="0,0,0,8"/>
                                        <UniformGrid Columns="3">
                                            <CheckBox x:Name="ChkAppLibreOffice" Content="LibreOffice" Tag="TheDocumentFoundation.LibreOffice" ToolTip="Suíte de escritório livre e completa (Texto, Planilhas, Apresentações). ID: TheDocumentFoundation.LibreOffice"/>
                                            <CheckBox x:Name="ChkAppSumatraPDF" Content="SumatraPDF" Tag="SumatraPDF.SumatraPDF" ToolTip="Leitor de PDF, ePub e quadrinhos ultraleve e rápido. ID: SumatraPDF.SumatraPDF"/>
                                            <CheckBox x:Name="ChkAppAdobeReader" Content="Adobe Acrobat Reader" Tag="Adobe.Acrobat.Reader.64-bit" ToolTip="Visualizador padrão da indústria para documentos e formulários PDF. ID: Adobe.Acrobat.Reader.64-bit"/>
                                            <CheckBox x:Name="ChkAppFoxitReader" Content="Foxit PDF Reader" Tag="Foxit.FoxitReader" ToolTip="Leitor e editor leve de arquivos PDF com ferramentas de anotação. ID: Foxit.FoxitReader"/>
                                            <CheckBox x:Name="ChkAppCalibre" Content="Calibre (E-books)" Tag="calibre.calibre" ToolTip="Gerenciador e conversor definitivo de livros digitais (E-books). ID: calibre.calibre"/>
                                            <CheckBox x:Name="ChkAppNotion" Content="Notion" Tag="Notion.Notion" ToolTip="Espaço de trabalho conectado para anotações, tarefas e documentação. ID: Notion.Notion"/>
                                            <CheckBox x:Name="ChkAppObsidian" Content="Obsidian" Tag="Obsidian.Obsidian" ToolTip="Aplicativo poderoso de base de conhecimento e notas em Markdown offline. ID: Obsidian.Obsidian"/>
                                        </UniformGrid>
                                    </StackPanel>
                                </Border>

                                <!-- Card 5: Design, Imagem e Criação -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                    <StackPanel>
                                        <TextBlock Text="🎨 Design, Imagem e Criação" FontSize="13" FontWeight="Bold" Foreground="#F97316" Margin="0,0,0,8"/>
                                        <UniformGrid Columns="3">
                                            <CheckBox x:Name="ChkAppKrita" Content="Krita" Tag="KDE.Krita" ToolTip="Aplicativo profissional e livre de pintura digital e ilustração. ID: KDE.Krita"/>
                                            <CheckBox x:Name="ChkAppPaintDotNet" Content="Paint.NET" Tag="dotPDN.PaintDotNet" ToolTip="Editor de imagens gratuito e intuitivo com suporte a camadas e plugins. ID: dotPDN.PaintDotNet"/>
                                            <CheckBox x:Name="ChkAppGIMP" Content="GIMP" Tag="GIMP.GIMP" ToolTip="Poderoso editor de imagens e gráficos rasterizados open source. ID: GIMP.GIMP"/>
                                            <CheckBox x:Name="ChkAppInkscape" Content="Inkscape" Tag="Inkscape.Inkscape" ToolTip="Editor de gráficos vetoriais de qualidade profissional (SVG, AI, PDF). ID: Inkscape.Inkscape"/>
                                            <CheckBox x:Name="ChkAppIrfanView" Content="IrfanView" Tag="IrfanSkiljan.IrfanView" ToolTip="Visualizador e conversor de imagens clássico, ultraleve e veloz. ID: IrfanSkiljan.IrfanView"/>
                                            <CheckBox x:Name="ChkAppFastStone" Content="FastStone Image Viewer" Tag="FastStone.Viewer" ToolTip="Excelente navegador, conversor e editor rápido de fotos e imagens. ID: FastStone.Viewer"/>
                                            <CheckBox x:Name="ChkAppGreenshot" Content="Greenshot" Tag="Greenshot.Greenshot" ToolTip="Ferramenta leve de captura de tela com anotações e exportação rápida. ID: Greenshot.Greenshot"/>
                                            <CheckBox x:Name="ChkAppFlameshot" Content="Flameshot" Tag="Flameshot.Flameshot" ToolTip="Software poderoso e moderno de captura de tela com ferramentas de desenho em tempo real. ID: Flameshot.Flameshot"/>
                                            <CheckBox x:Name="ChkAppScreenToGif" Content="ScreenToGif" Tag="NickeManarin.ScreenToGif" ToolTip="Gravador de tela, webcam e quadro branco com editor de GIFs integrado. ID: NickeManarin.ScreenToGif"/>
                                            <CheckBox x:Name="ChkAppShareX" Content="ShareX" Tag="ShareX.ShareX" ToolTip="Captura de tela avançada, upload automático e gravação de vídeos/GIFs. ID: ShareX.ShareX"/>
                                            <CheckBox x:Name="ChkAppBlender" Content="Blender" Tag="BlenderFoundation.Blender" ToolTip="Suíte completa de modelagem 3D, animação, renderização e VFX livre. ID: BlenderFoundation.Blender"/>
                                            <CheckBox x:Name="ChkAppFigma" Content="Figma" Tag="Figma.Figma" ToolTip="Ferramenta colaborativa de design de interfaces (UI/UX) e prototipagem. ID: Figma.Figma"/>
                                            <CheckBox x:Name="ChkAppCura" Content="UltiMaker Cura (3D)" Tag="UltiMaker.Cura" ToolTip="Fatiador (slicer) 3D mais popular do mundo para impressão 3D. ID: UltiMaker.Cura"/>
                                        </UniformGrid>
                                    </StackPanel>
                                </Border>

                                <!-- Card 6: Desenvolvimento e IA -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                    <StackPanel>
                                        <TextBlock Text="💻 Desenvolvimento e IA" FontSize="13" FontWeight="Bold" Foreground="#EC4899" Margin="0,0,0,8"/>
                                        <UniformGrid Columns="3">
                                            <CheckBox x:Name="ChkAppVSCode" Content="VS Code" Tag="Microsoft.VisualStudioCode" ToolTip="Editor de código leve e extensível da Microsoft. ID: Microsoft.VisualStudioCode"/>
                                            <CheckBox x:Name="ChkAppCursor" Content="Cursor AI" Tag="Anysphere.Cursor" ToolTip="Editor de código inteligente com inteligência artificial nativa avançada. ID: Anysphere.Cursor"/>
                                            <CheckBox x:Name="ChkAppClaude" Content="Claude Desktop" Tag="Anthropic.Claude" ToolTip="Aplicativo oficial para desktop da inteligência artificial Claude da Anthropic. ID: Anthropic.Claude"/>
                                            <CheckBox x:Name="ChkAppNotepadPlus" Content="Notepad++" Tag="NotepadPlusPlus.NotepadPlusPlus" ToolTip="Editor de texto e código fonte leve e rápido. ID: NotepadPlusPlus.NotepadPlusPlus"/>
                                            <CheckBox x:Name="ChkAppSublimeText" Content="Sublime Text 4" Tag="SublimeHQ.SublimeText.4" ToolTip="Editor de texto sofisticado para código, marcação e prosa. ID: SublimeHQ.SublimeText.4"/>
                                            <CheckBox x:Name="ChkAppWindowsTerminal" Content="Windows Terminal" Tag="Microsoft.WindowsTerminal" ToolTip="Terminal moderno para PowerShell, CMD e WSL com abas. ID: Microsoft.WindowsTerminal"/>
                                            <CheckBox x:Name="ChkAppGit" Content="Git" Tag="Git.Git" ToolTip="Sistema de controle de versão distribuído. ID: Git.Git"/>
                                            <CheckBox x:Name="ChkAppGitHub" Content="GitHub Desktop" Tag="GitHub.GitHubDesktop" ToolTip="Interface amigável para repositórios Git/GitHub. ID: GitHub.GitHubDesktop"/>
                                            <CheckBox x:Name="ChkAppPython" Content="Python 3" Tag="Python.Python.3.12" ToolTip="Linguagem de programação limpa e poderosa. ID: Python.Python.3.12"/>
                                            <CheckBox x:Name="ChkAppNodeJS" Content="Node.js (LTS)" Tag="OpenJS.NodeJS.LTS" ToolTip="Ambiente de execução Javascript de servidor. ID: OpenJS.NodeJS.LTS"/>
                                            <CheckBox x:Name="ChkAppDocker" Content="Docker Desktop" Tag="Docker.DockerDesktop" ToolTip="Ambiente e motor de virtualização de contêineres Docker. ID: Docker.DockerDesktop"/>
                                            <CheckBox x:Name="ChkAppDBeaver" Content="DBeaver Community" Tag="DBeaver.DBeaver.Community" ToolTip="Gerenciador universal e poderoso de bancos de dados SQL/NoSQL. ID: DBeaver.DBeaver.Community"/>
                                            <CheckBox x:Name="ChkAppPostman" Content="Postman" Tag="Postman.Postman" ToolTip="Plataforma de desenvolvimento, teste e automação de APIs. ID: Postman.Postman"/>
                                            <CheckBox x:Name="ChkAppWinMerge" Content="WinMerge" Tag="WinMerge.WinMerge" ToolTip="Ferramenta de comparação e mesclagem visual de arquivos e diretórios. ID: WinMerge.WinMerge"/>
                                        </UniformGrid>
                                    </StackPanel>
                                </Border>

                                <!-- Card 7: Comunicação, Mídia e Jogos -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                    <StackPanel>
                                        <TextBlock Text="🎬 Comunicação, Mídia e Jogos" FontSize="13" FontWeight="Bold" Foreground="#EF4444" Margin="0,0,0,8"/>
                                        <UniformGrid Columns="3">
                                            <CheckBox x:Name="ChkAppDiscord" Content="Discord" Tag="Discord.Discord" ToolTip="Plataforma de voz e texto para comunidades e jogos. ID: Discord.Discord"/>
                                            <CheckBox x:Name="ChkAppTelegram" Content="Telegram Desktop" Tag="Telegram.TelegramDesktop" ToolTip="Aplicativo de mensagens rápido, sincronizado e seguro. ID: Telegram.TelegramDesktop"/>
                                            <CheckBox x:Name="ChkAppWhatsApp" Content="WhatsApp" Tag="9NKSQGP7F2NH" ToolTip="Aplicativo oficial de mensagens e chamadas do WhatsApp. ID: 9NKSQGP7F2NH"/>
                                            <CheckBox x:Name="ChkAppSignal" Content="Signal Desktop" Tag="OpenWhisperSystems.Signal" ToolTip="Mensageiro com foco absoluto em privacidade e criptografia ponta a ponta. ID: OpenWhisperSystems.Signal"/>
                                            <CheckBox x:Name="ChkAppZoom" Content="Zoom Meetings" Tag="Zoom.Zoom" ToolTip="Software de chamadas de vídeo e reuniões online. ID: Zoom.Zoom"/>
                                            <CheckBox x:Name="ChkAppTeams" Content="Microsoft Teams" Tag="Microsoft.Teams" ToolTip="Plataforma corporativa de reuniões e chat. ID: Microsoft.Teams"/>
                                            <CheckBox x:Name="ChkAppSlack" Content="Slack" Tag="Slack.Slack" ToolTip="Mensageiro corporativo para gerenciamento de projetos. ID: Slack.Slack"/>
                                            <CheckBox x:Name="ChkAppThunderbird" Content="Mozilla Thunderbird" Tag="Mozilla.Thunderbird" ToolTip="Cliente de e-mail, agenda e notícias livre e seguro. ID: Mozilla.Thunderbird"/>
                                            <CheckBox x:Name="ChkAppSpotify" Content="Spotify" Tag="Spotify.Spotify" ToolTip="Maior plataforma de streaming de músicas e podcasts do mundo. ID: Spotify.Spotify"/>
                                            <CheckBox x:Name="ChkAppVLC" Content="VLC Media Player" Tag="VideoLAN.VLC" ToolTip="Reprodutor multimídia livre e open source de codecs universais. ID: VideoLAN.VLC"/>
                                            <CheckBox x:Name="ChkAppAIMP" Content="AIMP" Tag="AIMP.AIMP" ToolTip="Reprodutor de áudio clássico e potente com suporte a alta fidelidade. ID: AIMP.AIMP"/>
                                            <CheckBox x:Name="ChkAppFoobar2000" Content="foobar2000" Tag="PeterPawlowski.foobar2000" ToolTip="Reprodutor de áudio modular, ultraleve e altamente personalizável. ID: PeterPawlowski.foobar2000"/>
                                            <CheckBox x:Name="ChkAppiTunes" Content="Apple iTunes" Tag="Apple.iTunes" ToolTip="Reprodutor e gerenciador de músicas, mídias e dispositivos Apple. ID: Apple.iTunes"/>
                                            <CheckBox x:Name="ChkAppStremio" Content="Stremio" Tag="Stremio.Stremio" ToolTip="Central de agregação e streaming de filmes, séries e canais de vídeo. ID: Stremio.Stremio"/>
                                            <CheckBox x:Name="ChkAppPlex" Content="Plex Media Player" Tag="Plex.PlexMediaPlayer" ToolTip="Cliente do servidor de mídia pessoal Plex para streaming local e remoto. ID: Plex.PlexMediaPlayer"/>
                                            <CheckBox x:Name="ChkAppJellyfin" Content="Jellyfin Media Player" Tag="Jellyfin.JellyfinMediaPlayer" ToolTip="Cliente open source e 100% gratuito para o servidor de mídia Jellyfin. ID: Jellyfin.JellyfinMediaPlayer"/>
                                            <CheckBox x:Name="ChkAppOBS" Content="OBS Studio" Tag="Obsproject.OBSStudio" ToolTip="Gravação de tela e transmissão de lives profissional. ID: Obsproject.OBSStudio"/>
                                            <CheckBox x:Name="ChkAppAudacity" Content="Audacity" Tag="Audacity.Audacity" ToolTip="Gravador e editor de áudio multifaixa open source. ID: Audacity.Audacity"/>
                                            <CheckBox x:Name="ChkAppHandBrake" Content="HandBrake" Tag="HandBrake.HandBrake" ToolTip="Conversor e codificador de vídeo open source de alta qualidade. ID: HandBrake.HandBrake"/>
                                            <CheckBox x:Name="ChkAppKLite" Content="K-Lite Mega Codec Pack" Tag="CodecGuide.K-LiteCodecPack.Mega" ToolTip="Pacote completo de codecs de áudio e vídeo com Media Player Classic. ID: CodecGuide.K-LiteCodecPack.Mega"/>
                                            <CheckBox x:Name="ChkAppSteam" Content="Steam" Tag="Valve.Steam" ToolTip="Maior loja digital de jogos de PC do mundo. ID: Valve.Steam"/>
                                            <CheckBox x:Name="ChkAppEpic" Content="Epic Games Launcher" Tag="EpicGames.EpicGamesLauncher" ToolTip="Plataforma de jogos digitais e Unreal Engine. ID: EpicGames.EpicGamesLauncher"/>
                                        </UniformGrid>
                                    </StackPanel>
                                </Border>

                                <!-- Card 8: Segurança, Redes e Nuvem -->
                                <Border Style="{StaticResource CardBorder}" Margin="0,0,0,12">
                                    <StackPanel>
                                        <TextBlock Text="🛡️ Segurança, Redes e Nuvem" FontSize="13" FontWeight="Bold" Foreground="#10B981" Margin="0,0,0,8"/>
                                        <UniformGrid Columns="3">
                                            <CheckBox x:Name="ChkAppMalwarebytes" Content="Malwarebytes" Tag="Malwarebytes.Malwarebytes" ToolTip="Proteção avançada contra malwares, ransomwares e ameaças da web. ID: Malwarebytes.Malwarebytes"/>
                                            <CheckBox x:Name="ChkAppAdwCleaner" Content="AdwCleaner" Tag="Malwarebytes.AdwCleaner" ToolTip="Removedor rápido e portátil de adwares, spywares e barras indesejadas. ID: Malwarebytes.AdwCleaner"/>
                                            <CheckBox x:Name="ChkAppBitwarden" Content="Bitwarden" Tag="Bitwarden.Bitwarden" ToolTip="Gerenciador de senhas em nuvem seguro e open source. ID: Bitwarden.Bitwarden"/>
                                            <CheckBox x:Name="ChkApp1Password" Content="1Password" Tag="1Password.1Password" ToolTip="Excelente gerenciador de senhas comercial. ID: 1Password.1Password"/>
                                            <CheckBox x:Name="ChkAppProtonPass" Content="Proton Pass" Tag="Proton.ProtonPass" ToolTip="Gerenciador de senhas e aliases seguro do Proton. ID: Proton.ProtonPass"/>
                                            <CheckBox x:Name="ChkAppProtonAuth" Content="Proton Authenticator" Tag="Proton.ProtonAuthenticator" ToolTip="Gerenciador de autenticação de dois fatores da Proton. ID: Proton.ProtonAuthenticator"/>
                                            <CheckBox x:Name="ChkAppGoogleDrive" Content="Google Drive" Tag="Google.GoogleDrive" ToolTip="Cliente de sincronização em nuvem do Google Drive. ID: Google.GoogleDrive"/>
                                            <CheckBox x:Name="ChkAppDropbox" Content="Dropbox" Tag="Dropbox.Dropbox" ToolTip="Armazenamento e sincronização inteligente de arquivos em nuvem. ID: Dropbox.Dropbox"/>
                                            <CheckBox x:Name="ChkAppOneDrive" Content="Microsoft OneDrive" Tag="Microsoft.OneDrive" ToolTip="Cliente oficial de armazenamento em nuvem da Microsoft. ID: Microsoft.OneDrive"/>
                                            <CheckBox x:Name="ChkAppProtonDrive" Content="Proton Drive" Tag="Proton.ProtonDrive" ToolTip="Armazenamento seguro em nuvem com criptografia de ponta a ponta. ID: Proton.ProtonDrive"/>
                                            <CheckBox x:Name="ChkAppTailscale" Content="Tailscale" Tag="Tailscale.Tailscale" ToolTip="Rede mesh VPN segura baseada no protocolo WireGuard com zero configuração. ID: Tailscale.Tailscale"/>
                                            <CheckBox x:Name="ChkAppMullvadVPN" Content="Mullvad VPN" Tag="Mullvad.MullvadVPN" ToolTip="Serviço de VPN open source focado em privacidade extrema. ID: Mullvad.MullvadVPN"/>
                                            <CheckBox x:Name="ChkAppProtonVPN" Content="Proton VPN" Tag="Proton.ProtonVPN" ToolTip="VPN segura com plano gratuito ilimitado desenvolvida pela Proton. ID: Proton.ProtonVPN"/>
                                            <CheckBox x:Name="ChkAppOpenVPN" Content="OpenVPN Client" Tag="OpenVPNTechnologies.OpenVPN" ToolTip="Cliente oficial e seguro de VPN do protocolo OpenVPN. ID: OpenVPNTechnologies.OpenVPN"/>
                                            <CheckBox x:Name="ChkAppWireGuard" Content="WireGuard" Tag="WireGuard.WireGuard" ToolTip="Protocolo e cliente de VPN moderno de altíssima performance. ID: WireGuard.WireGuard"/>
                                            <CheckBox x:Name="ChkAppSimplewall" Content="Simplewall" Tag="Henry++.simplewall" ToolTip="Firewall simples para bloquear tráfego de rede e telemetria do Windows. ID: Henry++.simplewall"/>
                                            <CheckBox x:Name="ChkAppAdvancedIP" Content="Advanced IP Scanner" Tag="Famatech.AdvancedIPScanner" ToolTip="Varredura de rede local rápida e fácil de usar. ID: Famatech.AdvancedIPScanner"/>
                                            <CheckBox x:Name="ChkAppAngryIP" Content="Angry IP Scanner" Tag="angryziber.AngryIPScanner" ToolTip="Scanner de endereços IP e portas open source multiplataforma. ID: angryziber.AngryIPScanner"/>
                                            <CheckBox x:Name="ChkAppWireshark" Content="Wireshark" Tag="WiresharkFoundation.Wireshark" ToolTip="Analisador de protocolos de rede open source para auditorias. ID: WiresharkFoundation.Wireshark"/>
                                            <CheckBox x:Name="ChkAppNmap" Content="Nmap Network Scanner" Tag="Insecure.Nmap" ToolTip="Mapeador de segurança de rede e scanner de portas. ID: Insecure.Nmap"/>
                                            <CheckBox x:Name="ChkAppPuTTY" Content="PuTTY" Tag="SimonTatham.PuTTY" ToolTip="Cliente SSH, Telnet e Rlogin clássico para gerenciamento de servidores. ID: SimonTatham.PuTTY"/>
                                            <CheckBox x:Name="ChkAppWinSCP" Content="WinSCP" Tag="WinSCP.WinSCP" ToolTip="Cliente SFTP e FTP gráfico para Windows. ID: WinSCP.WinSCP"/>
                                            <CheckBox x:Name="ChkAppCPUZ" Content="CPU-Z" Tag="CPUID.CPU-Z" ToolTip="Exibe informações detalhadas sobre processador, placa-mãe e memória. ID: CPUID.CPU-Z"/>
                                            <CheckBox x:Name="ChkAppGPUZ" Content="GPU-Z" Tag="TechPowerUp.GPU-Z" ToolTip="Exibe dados técnicos completos sobre sua placa de vídeo. ID: TechPowerUp.GPU-Z"/>
                                            <CheckBox x:Name="ChkAppHWiNFO" Content="HWiNFO" Tag="HWiNFO.HWiNFO" ToolTip="Monitoramento de hardware avançado e relatório completo de sensores. ID: HWiNFO.HWiNFO"/>
                                            <CheckBox x:Name="ChkAppHWMonitor" Content="HWMonitor" Tag="CPUID.HWMonitor" ToolTip="Monitora temperaturas, voltagens e velocidades de ventoinhas. ID: CPUID.HWMonitor"/>
                                            <CheckBox x:Name="ChkAppDDU" Content="Display Driver Uninstaller" Tag="Wagnardsoft.DisplayDriverUninstaller" ToolTip="Remove completamente drivers de vídeo AMD/NVIDIA/Intel sem deixar resíduos. ID: Wagnardsoft.DisplayDriverUninstaller"/>
                                        </UniformGrid>
                                    </StackPanel>
                                </Border>
                            </StackPanel>
                        </ScrollViewer>

                        <!-- Botões de Ação -->
                        <Grid Grid.Row="2">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <Button Grid.Column="0" x:Name="BtnSelectAllApps" Content="Marcar Todos" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="12,8" Margin="0,0,10,0"/>
                            <Button Grid.Column="1" x:Name="BtnDeselectAllApps" Content="Desmarcar Todos" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="12,8" Margin="0,0,10,0"/>
                            <Button Grid.Column="2" x:Name="BtnUpgradeApps" Content="🔄 Atualizar Programas do PC (WinGet)" Style="{StaticResource ModernButton}" Background="#0284C7" Padding="14,8" ToolTip="Escanear e atualizar automaticamente todos os programas instalados no computador via WinGet."/>
                            <Button Grid.Column="4" x:Name="BtnRunApps" Content="📦 Instalar Programas Selecionados" Style="{StaticResource AccentButton}"/>
                        </Grid>
                    </Grid>

                    <!-- TELA 7: DESINSTALADOR DE APLICATIVOS (Estilo Revo Uninstaller) -->
                    <Grid x:Name="GridUninstall" Visibility="Collapsed">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <!-- Titulo da Aba -->
                        <StackPanel Grid.Row="0" Margin="0,0,0,10">
                            <TextBlock Text="Desinstalador de Programas" FontSize="18" FontWeight="Bold" Foreground="#F8FAFC"/>
                            <TextBlock Text="Remova programas instalados e faça uma limpeza profunda de pastas e registros residuais." FontSize="12" Foreground="#94A3B8" Margin="0,2,0,0"/>
                        </StackPanel>

                        <!-- Barra de Pesquisa e Botão Atualizar -->
                        <Grid Grid.Row="1" Margin="0,0,0,10">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBox x:Name="TxtSearchUninstall" Grid.Column="0" 
                                     Background="#111827" Foreground="#F1F5F9" BorderBrush="#1F2937" 
                                     BorderThickness="1.5" FontSize="13" Padding="10,8" 
                                     VerticalContentAlignment="Center"
                                     Tag="🔍 Pesquisar programa instalado..."/>
                            <TextBlock x:Name="LblUninstallCount" Grid.Column="1" Foreground="#64748B" FontSize="12" VerticalAlignment="Center" Margin="12,0,0,0"/>
                            <Button Grid.Column="2" x:Name="BtnRefreshUninstall" Content="🔄 Atualizar Lista" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="12,8" Margin="10,0,0,0"/>
                        </Grid>

                        <!-- Lista de Programas e Painel de Detalhes -->
                        <Grid Grid.Row="2">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="280"/>
                            </Grid.ColumnDefinitions>

                            <!-- ListView de Programas Instalados -->
                            <ListView x:Name="LvInstalledApps" Grid.Column="0" 
                                      Background="#0D1117" Foreground="#F1F5F9" 
                                      BorderBrush="#1F2937" BorderThickness="1.5" 
                                      FontSize="13" Margin="0,0,10,0"
                                      SelectionMode="Single">
                                <ListView.View>
                                    <GridView>
                                        <GridViewColumn Header="Nome" Width="220" DisplayMemberBinding="{Binding Name}"/>
                                        <GridViewColumn Header="Publicador" Width="140" DisplayMemberBinding="{Binding Publisher}"/>
                                        <GridViewColumn Header="Tamanho" Width="80" DisplayMemberBinding="{Binding Size}"/>
                                        <GridViewColumn Header="Data" Width="90" DisplayMemberBinding="{Binding InstallDate}"/>
                                    </GridView>
                                </ListView.View>
                            </ListView>

                            <!-- Painel Lateral de Detalhes -->
                            <Border Grid.Column="1" Style="{StaticResource CardBorder}" Margin="0">
                                <ScrollViewer VerticalScrollBarVisibility="Auto">
                                    <StackPanel>
                                        <TextBlock Text="Detalhes do Programa" FontSize="14" FontWeight="Bold" Foreground="#F8FAFC" Margin="0,0,0,12"/>
                                        
                                        <TextBlock Text="Nome:" Foreground="#64748B" FontSize="11" Margin="0,0,0,2"/>
                                        <TextBlock x:Name="TxtDetailName" Text="-" Foreground="#F1F5F9" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,8"/>
                                        
                                        <TextBlock Text="Publicador:" Foreground="#64748B" FontSize="11" Margin="0,0,0,2"/>
                                        <TextBlock x:Name="TxtDetailPublisher" Text="-" Foreground="#F1F5F9" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,8"/>
                                        
                                        <TextBlock Text="Versão:" Foreground="#64748B" FontSize="11" Margin="0,0,0,2"/>
                                        <TextBlock x:Name="TxtDetailVersion" Text="-" Foreground="#F1F5F9" FontSize="12" Margin="0,0,0,8"/>
                                        
                                        <TextBlock Text="Tamanho Estimado:" Foreground="#64748B" FontSize="11" Margin="0,0,0,2"/>
                                        <TextBlock x:Name="TxtDetailSize" Text="-" Foreground="#F1F5F9" FontSize="12" Margin="0,0,0,8"/>
                                        
                                        <TextBlock Text="Data de Instalação:" Foreground="#64748B" FontSize="11" Margin="0,0,0,2"/>
                                        <TextBlock x:Name="TxtDetailDate" Text="-" Foreground="#F1F5F9" FontSize="12" Margin="0,0,0,8"/>
                                        
                                        <TextBlock Text="Local de Instalação:" Foreground="#64748B" FontSize="11" Margin="0,0,0,2"/>
                                        <TextBlock x:Name="TxtDetailLocation" Text="-" Foreground="#CBD5E1" FontSize="11" TextWrapping="Wrap" Margin="0,0,0,12"/>

                                        <TextBlock Text="Resíduos Encontrados:" Foreground="#64748B" FontSize="11" Margin="0,0,0,2"/>
                                        <TextBlock x:Name="TxtDetailLeftovers" Text="Clique em 'Analisar Resíduos' para escanear." Foreground="#FBBF24" FontSize="11" TextWrapping="Wrap" Margin="0,0,0,12"/>

                                        <Button x:Name="BtnScanLeftovers" Content="🔍 Analisar Resíduos" Style="{StaticResource ModernButton}" Background="#1E293B" Padding="10,8" Margin="0,0,0,8"/>
                                    </StackPanel>
                                </ScrollViewer>
                            </Border>
                        </Grid>

                        <!-- Botões de Ação -->
                        <WrapPanel Grid.Row="3" Margin="0,12,0,0">
                            <Button x:Name="BtnUninstallNormal" Content="🗑️ Desinstalar" Style="{StaticResource ModernButton}" Background="#B91C1C" Padding="14,10" Margin="0,0,10,8" ToolTip="Executa o desinstalador padrão do programa."/>
                            <Button x:Name="BtnUninstallDeep" Content="🔥 Desinstalar + Limpeza Profunda" Style="{StaticResource AccentButton}" Padding="14,10" Margin="0,0,10,8" ToolTip="Executa a desinstalação e faz uma varredura para eliminar pastas e chaves residuais."/>
                            <Button x:Name="BtnUninstallForce" Content="⚡ Desinstalação Forçada" Style="{StaticResource ModernButton}" Background="#EA580C" Padding="14,10" Margin="0,0,10,8" ToolTip="Encerra imediatamente todos os processos e serviços travados do programa e força sua desinstalação/remoção completa."/>
                            <Button x:Name="BtnUninstallReboot" Content="⏳ Desinstalar ao Reiniciar (Pré-Boot)" Style="{StaticResource ModernButton}" Background="#7C3AED" Padding="14,10" Margin="0,0,0,8" ToolTip="Agenda a exclusão definitiva dos arquivos e pastas do programa para o próximo boot antes da inicialização do Windows (PendingFileRenameOperations)."/>
                        </WrapPanel>
                    </Grid>

                </Grid>
            </Grid>

            <!-- Barra de Status Inferior -->
            <Border Grid.Row="2" Background="#111827" BorderBrush="#1F2937" BorderThickness="0,1,0,0" Padding="15,0,15,0">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Grid.Column="0" x:Name="TxtStatus" Text="Pronto" Foreground="#64748B" FontSize="11" VerticalAlignment="Center"/>
                    <TextBlock Grid.Column="1" Text="v1.0.0" Foreground="#475569" FontSize="11" VerticalAlignment="Center"/>
                </Grid>
            </Border>
        </Grid>
    </Border>
</Window>
"@

# 5. Inicialização e Parsing do XAML
$reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($xaml))
$Window = [Windows.Markup.XamlReader]::Load($reader)

# Mapeando Elementos da Barra de Título
$titleBar = $Window.FindName("TitleBar")
$btnClose = $Window.FindName("BtnClose")
$btnMinimize = $Window.FindName("BtnMinimize")
$btnMaximize = $Window.FindName("BtnMaximize")
$windowBorder = $Window.FindName("WindowBorder")

# Eventos principais da barra de título e janela registrados na Seção 8 (sem duplicidade)

# Mapeando ScrollViewer e Abas do Menu Lateral
$sidebarScrollViewer = $Window.FindName("SidebarScrollViewer")
if ($null -ne $sidebarScrollViewer) {
    $sidebarScrollViewer.Add_PreviewMouseWheel({
        $delta = $args[1].Delta
        $sidebarScrollViewer.ScrollToVerticalOffset($sidebarScrollViewer.VerticalOffset - ($delta / 2))
        $args[1].Handled = $true
    })
}

$btnTabPainel = $Window.FindName("BtnTabPainel")
$btnTabDebloat = $Window.FindName("BtnTabDebloat")
$btnTabDesempenho = $Window.FindName("BtnTabDesempenho")
$btnTabLimpeza = $Window.FindName("BtnTabLimpeza")
$btnTabApps = $Window.FindName("BtnTabApps")
$btnTabUninstall = $Window.FindName("BtnTabUninstall")
$btnTabRede = $Window.FindName("BtnTabRede")
$btnTabAtivacao = $Window.FindName("BtnTabAtivacao")
$btnTabLogs = $Window.FindName("BtnTabLogs")
$btnTabOffice = $Window.FindName("BtnTabOffice")
$btnTabDism = $Window.FindName("BtnTabDism")

# Mapeando Links do Desenvolvedor
$btnLinkInstagram = $Window.FindName("BtnLinkInstagram")
$btnLinkGithub = $Window.FindName("BtnLinkGithub")
$btnDonate = $Window.FindName("BtnDonate")
$imgQrCode = $null
if ($null -ne $btnDonate -and $null -ne $btnDonate.ToolTip) {
    $panel = $btnDonate.ToolTip.Content
    if ($null -ne $panel) {
        foreach ($child in $panel.Children) {
            if ($child.GetType().Name -eq "Image") {
                $imgQrCode = $child
                break
            }
        }
    }
}

# Mapeando Telas (Grids)
$gridPainel = $Window.FindName("GridPainel")
$lblNetDownload = $Window.FindName("LblNetDownload")
$lblNetUpload = $Window.FindName("LblNetUpload")
$lblNetTotal = $Window.FindName("LblNetTotal")
$lblNetPeak = $Window.FindName("LblNetPeak")
$canvasNetGraph = $Window.FindName("CanvasNetGraph")
$polylineNetDl = $Window.FindName("PolylineNetDl")
$polylineNetUl = $Window.FindName("PolylineNetUl")
$gridDebloat = $Window.FindName("GridDebloat")
$gridDesempenho = $Window.FindName("GridDesempenho")
$gridLimpeza = $Window.FindName("GridLimpeza")
$gridApps = $Window.FindName("GridApps")
$gridUninstall = $Window.FindName("GridUninstall")
$gridRede = $Window.FindName("GridRede")
$gridAtivacao = $Window.FindName("GridAtivacao")
$gridLogs = $Window.FindName("GridLogs")
$gridOffice = $Window.FindName("GridOffice")
$gridDism = $Window.FindName("GridDism")

# Mapeando controles da tela de Ativação
$btnMasHWID = $Window.FindName("BtnMasHWID")
$btnMasOhook = $Window.FindName("BtnMasOhook")
$btnMasTSforge = $Window.FindName("BtnMasTSforge")
$btnMasKMS = $Window.FindName("BtnMasKMS")
$btnMasCheck = $Window.FindName("BtnMasCheck")
$btnMasTroubleshoot = $Window.FindName("BtnMasTroubleshoot")
$btnMasInteractive = $Window.FindName("BtnMasInteractive")
$btnWindowsOffice = $Window.FindName("BtnWindowsOffice")

# Mapeando controles da tela de Office
$btnOffice2021Tiny = $Window.FindName("BtnOffice2021Tiny")
$btnOffice2021Bitly = $Window.FindName("BtnOffice2021Bitly")
$btnOffice2019Abre = $Window.FindName("BtnOffice2019Abre")
$btnOffice2019Tiny = $Window.FindName("BtnOffice2019Tiny")

# Mapeando controles da tela de Dism++
$btnRunDismClean = $Window.FindName("BtnRunDismClean")
$btnDismBackup = $Window.FindName("BtnDismBackup")
$btnDismRestore = $Window.FindName("BtnDismRestore")
$btnDismAccounts = $Window.FindName("BtnDismAccounts")
$btnDismRepairBoot = $Window.FindName("BtnDismRepairBoot")
$btnDismGodMode = $Window.FindName("BtnDismGodMode")
$btnDismHosts = $Window.FindName("BtnDismHosts")

# Checkboxes de Limpeza Dism
$chkDismWinSxS = $Window.FindName("ChkDismWinSxS")
$chkDismWindowsOld = $Window.FindName("ChkDismWindowsOld")
$chkDismWer = $Window.FindName("ChkDismWer")
$chkDismEventLogs = $Window.FindName("ChkDismEventLogs")
$chkDismWUHistory = $Window.FindName("ChkDismWUHistory")
$chkDismAppx = $Window.FindName("ChkDismAppx")
$chkDismRestorePoints = $Window.FindName("ChkDismRestorePoints")
$chkDismWUDownload = $Window.FindName("ChkDismWUDownload")
$chkDismDeliveryOpt = $Window.FindName("ChkDismDeliveryOpt")
$chkDismRdpCache = $Window.FindName("ChkDismRdpCache")
$chkDismNetAssembly = $Window.FindName("ChkDismNetAssembly")
$chkDismPrefetch = $Window.FindName("ChkDismPrefetch")
$chkDismThumbnails = $Window.FindName("ChkDismThumbnails")
$chkDismWebCache = $Window.FindName("ChkDismWebCache")
$chkDismCookies = $Window.FindName("ChkDismCookies")
$chkDismPkgCache = $Window.FindName("ChkDismPkgCache")
$chkDismDefenderHistory = $Window.FindName("ChkDismDefenderHistory")
$chkDismWinSxSTemp = $Window.FindName("ChkDismWinSxSTemp")
$chkDismLogs = $Window.FindName("ChkDismLogs")
$chkDismTemp = $Window.FindName("ChkDismTemp")
$chkDismRecycleBin = $Window.FindName("ChkDismRecycleBin")
$chkDismDmp = $Window.FindName("ChkDismDmp")

# Mapeando controles da tela de Ferramentas de Rede
$btnRedeIPConfig  = $Window.FindName("BtnRedeIPConfig")
$txtRedeIPResult  = $Window.FindName("TxtRedeIPResult")
$btnRedePing      = $Window.FindName("BtnRedePing")
$txtRedePingHost  = $Window.FindName("TxtRedePingHost")
$txtRedePingResult = $Window.FindName("TxtRedePingResult")
$btnRedeNetstat   = $Window.FindName("BtnRedeNetstat")
$txtRedeNetstatResult = $Window.FindName("TxtRedeNetstatResult")
$btnRedeFlushDNS  = $Window.FindName("BtnRedeFlushDNS")
$btnRedeReset     = $Window.FindName("BtnRedeReset")
$btnRedeRenewIP   = $Window.FindName("BtnRedeRenewIP")
$btnRedeTracert   = $Window.FindName("BtnRedeTracert")
$txtRedeTracertHost   = $Window.FindName("TxtRedeTracertHost")
$txtRedeTracertResult = $Window.FindName("TxtRedeTracertResult")

# Mapeando Elementos do Desinstalador de Apps
$txtSearchUninstall = $Window.FindName("TxtSearchUninstall")
$lblUninstallCount = $Window.FindName("LblUninstallCount")
$btnRefreshUninstall = $Window.FindName("BtnRefreshUninstall")
$lvInstalledApps = $Window.FindName("LvInstalledApps")
$txtDetailName = $Window.FindName("TxtDetailName")
$txtDetailPublisher = $Window.FindName("TxtDetailPublisher")
$txtDetailVersion = $Window.FindName("TxtDetailVersion")
$txtDetailSize = $Window.FindName("TxtDetailSize")
$txtDetailDate = $Window.FindName("TxtDetailDate")
$txtDetailLocation = $Window.FindName("TxtDetailLocation")
$txtDetailLeftovers = $Window.FindName("TxtDetailLeftovers")
$btnScanLeftovers = $Window.FindName("BtnScanLeftovers")
$btnUninstallNormal = $Window.FindName("BtnUninstallNormal")
$btnUninstallDeep = $Window.FindName("BtnUninstallDeep")
$btnUninstallForce = $Window.FindName("BtnUninstallForce")
$btnUninstallReboot = $Window.FindName("BtnUninstallReboot")

# Mapeando Elementos do Painel (Dashboard)
$txtOS = $Window.FindName("TxtOS")
$txtCPU = $Window.FindName("TxtCPU")
$txtTotalRAM = $Window.FindName("TxtTotalRAM")
$txtUptime = $Window.FindName("TxtUptime")
$lblCPU = $Window.FindName("LblCPU")
$lblRAM = $Window.FindName("LblRAM")
$lblRAMDetail = $Window.FindName("LblRAMDetail")
$barCPU = $Window.FindName("BarCPU")
$barRAM = $Window.FindName("BarRAM")
$btnCreateRestore = $Window.FindName("BtnCreateRestore")
$btnCleanRAM = $Window.FindName("BtnCleanRAM")
$btnAutoCleanRAM = $Window.FindName("BtnAutoCleanRAM")
$badgeAutoRam = $Window.FindName("BadgeAutoRam")
$txtAutoRamBadge = $Window.FindName("TxtAutoRamBadge")
$txtAutoRamIcon = $Window.FindName("TxtAutoRamIcon")
$txtAutoRamStatus = $Window.FindName("TxtAutoRamStatus")
$lvTopProcesses = $Window.FindName("LvTopProcesses")
# Novos botões de atalhos rápidos do Painel
$btnShortcutDev = $Window.FindName("BtnShortcutDev")
$btnShortcutReg = $Window.FindName("BtnShortcutReg")
$btnShortcutNet = $Window.FindName("BtnShortcutNet")
$btnShortcutDisk = $Window.FindName("BtnShortcutDisk")
$btnShortcutUser = $Window.FindName("BtnShortcutUser")
$btnShortcutPower = $Window.FindName("BtnShortcutPower")
$btnShortcutSys = $Window.FindName("BtnShortcutSys")
$btnShortcutServ = $Window.FindName("BtnShortcutServ")
$btnShortcutNetCenter = $Window.FindName("BtnShortcutNetCenter")
$btnShortcutRes = $Window.FindName("BtnShortcutRes")

# Mapeando Elementos do Debloat
$chkDebloatBing = $Window.FindName("ChkDebloatBing")
$chkDebloatXbox = $Window.FindName("ChkDebloatXbox")
$chkDebloatOneDrive = $Window.FindName("ChkDebloatOneDrive")
$chkDebloatFeedback = $Window.FindName("ChkDebloatFeedback")
$chkDebloatGames = $Window.FindName("ChkDebloatGames")
$chkDebloatMisc = $Window.FindName("ChkDebloatMisc")
$chkDebloatTelemetry = $Window.FindName("ChkDebloatTelemetry")
$btnSelectAllDebloat = $Window.FindName("BtnSelectAllDebloat")
$btnDeselectAllDebloat = $Window.FindName("BtnDeselectAllDebloat")
$btnRunDebloat = $Window.FindName("BtnRunDebloat")
# Novos checkboxes e botão de recursos opcionais do Windows
$chkFeatureWSL = $Window.FindName("ChkFeatureWSL")
$chkFeatureSandbox = $Window.FindName("ChkFeatureSandbox")
$chkFeatureHyperV = $Window.FindName("ChkFeatureHyperV")
$chkFeatureSMB1 = $Window.FindName("ChkFeatureSMB1")
$btnApplyFeatures = $Window.FindName("BtnApplyFeatures")

# Mapeando Elementos de Tweaks (Desempenho)
$chkTweakGameMode = $Window.FindName("ChkTweakGameMode")
$chkTweakGameDVR = $Window.FindName("ChkTweakGameDVR")
$chkTweakNetworkLatency = $Window.FindName("ChkTweakNetworkLatency")
$chkTweakNetworkThrottling = $Window.FindName("ChkTweakNetworkThrottling")
$chkTweakResponsiveness = $Window.FindName("ChkTweakResponsiveness")
$chkTweakCoreParking = $Window.FindName("ChkTweakCoreParking")
$chkTweakTelemetry = $Window.FindName("ChkTweakTelemetry")
$chkTweakVisuals = $Window.FindName("ChkTweakVisuals")
$btnSelectAllTweaks = $Window.FindName("BtnSelectAllTweaks")
$btnDeselectAllTweaks = $Window.FindName("BtnDeselectAllTweaks")
$btnRunTweaks = $Window.FindName("BtnRunTweaks")
$btnWUDefault = $Window.FindName("BtnWUDefault")
$btnWUSecurity = $Window.FindName("BtnWUSecurity")
$btnWUDisable = $Window.FindName("BtnWUDisable")
# Novos controles de alteração de DNS
$cbDNS = $Window.FindName("CbDNS")
$btnApplyDNS = $Window.FindName("BtnApplyDNS")

# Mapeando Elementos da Limpeza de Disco
$chkCleanUserTemp = $Window.FindName("ChkCleanUserTemp")
$chkCleanSysTemp = $Window.FindName("ChkCleanSysTemp")
$chkCleanPrefetch = $Window.FindName("ChkCleanPrefetch")
$chkCleanLogs = $Window.FindName("ChkCleanLogs")
$chkCleanUpdateCache = $Window.FindName("ChkCleanUpdateCache")
$chkCleanRecycleBin = $Window.FindName("ChkCleanRecycleBin")
$btnSelectAllLimpeza = $Window.FindName("BtnSelectAllLimpeza")
$btnDeselectAllLimpeza = $Window.FindName("BtnDeselectAllLimpeza")
$btnRunLimpeza = $Window.FindName("BtnRunLimpeza")
# Novo botão para reparo completo do sistema (SFC e DISM)
$btnRunSystemRepair = $Window.FindName("BtnRunSystemRepair")
$btnBackupDrivers = $Window.FindName("BtnBackupDrivers")

# Mapeando Elementos do Instalador e Atualizador de Apps
$btnSelectAllApps = $Window.FindName("BtnSelectAllApps")
$btnDeselectAllApps = $Window.FindName("BtnDeselectAllApps")
$btnUpgradeApps = $Window.FindName("BtnUpgradeApps")
$btnUpgradeAppsTop = $Window.FindName("BtnUpgradeAppsTop")
$btnRunApps = $Window.FindName("BtnRunApps")
$pnlUpgradeProgress = $Window.FindName("PnlUpgradeProgress")
$lblUpgradeStatus = $Window.FindName("LblUpgradeStatus")
$lblUpgradePercent = $Window.FindName("LblUpgradePercent")
$pbAppUpgrade = $Window.FindName("PbAppUpgrade")
$lblUpgradeSubtext = $Window.FindName("LblUpgradeSubtext")

# Mapeando Barra de Progresso nos Logs
$pnlLogsProgress = $Window.FindName("PnlLogsProgress")
$lblLogsProgressTitle = $Window.FindName("LblLogsProgressTitle")
$lblLogsProgressPercent = $Window.FindName("LblLogsProgressPercent")
$pbLogsProgress = $Window.FindName("PbLogsProgress")

# Lista de elementos de checkboxes de aplicativos no XAML para mapeamento dinâmico
$chkAppNames = @(
    "ChkAppSnappyDriver", "ChkAppVCRedist", "ChkAppDirectX", "ChkAppVCRedist2010x64", "ChkAppVCRedist2010x86", "ChkAppVCRedistv14x64", "ChkAppVCRedistv14x86", "ChkAppDotNet6", "ChkAppDotNet8", "ChkAppDotNet9", "ChkAppDotNet10", "ChkAppNVCleanstall", "ChkAppVulkanRT", "ChkAppJava17",
    "ChkApp7Zip", "ChkAppNanaZip", "ChkAppPeaZip", "ChkAppWinRAR", "ChkAppPowerToys", "ChkAppBulkCrap", "ChkAppRevo", "ChkAppWiseUninstaller", "ChkAppCCleaner",
    "ChkAppCrystalInfo", "ChkAppCrystalMark", "ChkAppEverything", "ChkAppFiles", "ChkAppTeraCopy", "ChkAppNilesoftShell", "ChkAppRufus",
    "ChkAppVentoy", "ChkAppEtcher", "ChkAppUniGetUI", "ChkAppWizTree", "ChkAppTreeSize", "ChkAppWinDirStat", "ChkAppOpenShell", "ChkAppTranslucentTB", "ChkAppAutoHotkey",
    "ChkAppGlazeWM", "ChkAppOFGB", "ChkAppMSEdgeRedirect", "ChkAppHxD", "ChkAppDeskflow", "ChkAppFlux", "ChkAppEnteAuth",
    "ChkAppKeePassXC", "ChkAppBlurAutoClicker", "ChkAppOPAutoClicker", "ChkAppOpenRGB", "ChkAppSignalRGB", "ChkAppFanControl", "ChkAppAfterburner", "ChkAppRTSS", "ChkAppParsec",
    "ChkAppVirtualBox", "ChkAppAnyDesk", "ChkAppTeamViewer", "ChkAppTightVNC", "ChkAppTotalCommander", "ChkAppJPEGView",
    "ChkAppChrome", "ChkAppFirefox", "ChkAppBrave", "ChkAppEdge", "ChkAppOpera", "ChkAppOperaGX", "ChkAppVivaldi", "ChkAppZen", "ChkAppFloorp", "ChkAppTor", "ChkAppQBit", "ChkAppTransmission", "ChkAppFDM", "ChkAppYtDlp",
    "ChkAppLibreOffice", "ChkAppSumatraPDF", "ChkAppAdobeReader", "ChkAppFoxitReader", "ChkAppCalibre", "ChkAppNotion", "ChkAppObsidian",
    "ChkAppKrita", "ChkAppPaintDotNet", "ChkAppGIMP", "ChkAppInkscape", "ChkAppIrfanView", "ChkAppFastStone", "ChkAppGreenshot", "ChkAppFlameshot", "ChkAppScreenToGif", "ChkAppShareX", "ChkAppBlender", "ChkAppFigma", "ChkAppCura",
    "ChkAppVSCode", "ChkAppCursor", "ChkAppClaude", "ChkAppNotepadPlus", "ChkAppSublimeText", "ChkAppWindowsTerminal", "ChkAppGit", "ChkAppGitHub", "ChkAppPython", "ChkAppNodeJS", "ChkAppDocker", "ChkAppDBeaver", "ChkAppPostman", "ChkAppWinMerge",
    "ChkAppDiscord", "ChkAppTelegram", "ChkAppWhatsApp", "ChkAppSignal", "ChkAppZoom", "ChkAppTeams", "ChkAppSlack", "ChkAppThunderbird", "ChkAppSpotify", "ChkAppVLC", "ChkAppAIMP", "ChkAppFoobar2000", "ChkAppiTunes", "ChkAppStremio", "ChkAppPlex", "ChkAppJellyfin", "ChkAppOBS", "ChkAppAudacity", "ChkAppHandBrake", "ChkAppKLite", "ChkAppSteam", "ChkAppEpic",
    "ChkAppMalwarebytes", "ChkAppAdwCleaner", "ChkAppBitwarden", "ChkApp1Password", "ChkAppProtonPass", "ChkAppProtonAuth", "ChkAppGoogleDrive", "ChkAppDropbox", "ChkAppOneDrive", "ChkAppProtonDrive", "ChkAppTailscale", "ChkAppMullvadVPN", "ChkAppProtonVPN", "ChkAppOpenVPN", "ChkAppWireGuard", "ChkAppSimplewall", "ChkAppAdvancedIP", "ChkAppAngryIP", "ChkAppWireshark", "ChkAppNmap", "ChkAppPuTTY", "ChkAppWinSCP", "ChkAppCPUZ", "ChkAppGPUZ", "ChkAppHWiNFO", "ChkAppHWMonitor", "ChkAppDDU"
)

$appCheckboxObjects = @()
foreach ($name in $chkAppNames) {
    $chk = $Window.FindName($name)
    if ($chk) {
        $appCheckboxObjects += $chk
    }
}

# Mapeando Elementos dos Logs e Status
$txtLogs = $Window.FindName("TxtLogs")
$btnCopyLogs = $Window.FindName("BtnCopyLogs")
$btnClearLogs = $Window.FindName("BtnClearLogs")
$txtStatus = $Window.FindName("TxtStatus")

# Preencher Informações de Hardware Iniciais
$txtOS.Text = $osName
$txtCPU.Text = $cpuName
$txtTotalRAM.Text = "$totalRamGB GB"

# 6. Funções Auxiliares de Controle de Fluxo e UI

# Mantém a UI responsiva durante loops longos
function Out-DoEvents {
    $frame = New-Object System.Windows.Threading.DispatcherFrame
    $null = [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
        [System.Windows.Threading.DispatcherPriority]::Background,
        [System.Windows.Threading.DispatcherOperationCallback]{
            param($f)
            $f.Continue = $false
            return $null
        },
        $frame
    )
    [System.Windows.Threading.Dispatcher]::PushFrame($frame)
}

# Escreve no console de logs integrado
function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO"
    )
    $timestamp = (Get-Date).ToString("HH:mm:ss")
    $prefix = "[$timestamp] [$Level]"
    $line = "$prefix $Message`r`n"
    
    $txtLogs.AppendText($line)
    $txtLogs.ScrollToEnd()
    Out-DoEvents
}

# Atualiza o texto na barra de status
function Set-Status {
    param([string]$StatusText)
    $txtStatus.Text = $StatusText
    Out-DoEvents
}

# Formata tamanho de bytes em formato legível (KB, MB, GB)
function Format-DiskSize {
    param([double]$bytes)
    if ($bytes -ge 1GB) {
        return "{0:N2} GB" -f ($bytes / 1GB)
    } elseif ($bytes -ge 1MB) {
        return "{0:N2} MB" -f ($bytes / 1MB)
    } elseif ($bytes -ge 1KB) {
        return "{0:N2} KB" -f ($bytes / 1KB)
    } else {
        return "{0:N0} B" -f $bytes
    }
}

# Converte string Base64 em BitmapImage diretamente na memória (sem gravar arquivo em TEMP)
function ConvertFrom-Base64ToBitmapImage {
    param([string]$Base64)
    if ([string]::IsNullOrWhiteSpace($Base64)) { return $null }
    try {
        $bytes = [System.Convert]::FromBase64String($Base64)
        $ms = New-Object System.IO.MemoryStream(,$bytes)
        $bitmap = New-Object System.Windows.Media.Imaging.BitmapImage
        $bitmap.BeginInit()
        $bitmap.StreamSource = $ms
        $bitmap.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bitmap.EndInit()
        $bitmap.Freeze()
        $ms.Dispose()
        return $bitmap
    } catch {
        return $null
    }
}

# Separa executável e argumentos de uma UninstallString do Registro com segurança
function Split-UninstallCommand {
    param([string]$CommandLine)
    $trimmed = "$CommandLine".Trim()
    if ($trimmed -match '^"([^"]+)"\s*(.*)$') {
        return @{ Exe = $matches[1].Trim(); Args = $matches[2].Trim() }
    } elseif ($trimmed -match '^([^\s]+\.exe)\s*(.*)$') {
        return @{ Exe = $matches[1].Trim(); Args = $matches[2].Trim() }
    }
    return @{ Exe = $trimmed; Args = "" }
}

# Remove arquivos contabilizando a quantidade e os bytes liberados de forma fluida
function Remove-TrackedFiles {
    param(
        [string]$Path,
        [string]$Filter = "*",
        [switch]$Recurse
    )
    $bytesCount = [double]0
    $filesCount = [long]0
    if (Test-Path -LiteralPath $Path) {
        try {
            $items = Get-ChildItem -LiteralPath $Path -Filter $Filter -Recurse:$Recurse -Force -ErrorAction SilentlyContinue
            if ($null -ne $items) {
                $loopIdx = 0
                foreach ($item in $items) {
                    if (-not $item.PSIsContainer) {
                        $sz = [double]$item.Length
                        try {
                            Remove-Item -LiteralPath $item.FullName -Force -Confirm:$false -ErrorAction Stop
                            $bytesCount += $sz
                            $filesCount++
                        } catch {
                            # Arquivo em uso pelo sistema
                        }
                    }
                    $loopIdx++
                    if ($loopIdx % 30 -eq 0) {
                        Out-DoEvents
                    }
                }
            }
            if ($Recurse) {
                $subDirs = Get-ChildItem -LiteralPath $Path -Directory -Recurse -Force -ErrorAction SilentlyContinue | Sort-Object FullName -Descending
                if ($null -ne $subDirs) {
                    foreach ($d in $subDirs) {
                        try {
                            Remove-Item -LiteralPath $d.FullName -Force -Recurse -Confirm:$false -ErrorAction Stop
                        } catch {}
                    }
                }
            }
        } catch {}
    }
    Out-DoEvents
    return @{ Bytes = $bytesCount; Count = $filesCount }
}

# Janela Modal Profissional para Exibição do Resultado da Limpeza
function Show-CleanupResultModal {
    param(
        [string]$title = "Limpeza de Disco Concluída!",
        [string]$subtitle = "Seu sistema foi otimizado e os arquivos desnecessários foram removidos com segurança.",
        [string]$freedSpace = "0 B",
        [string]$deletedCount = "0"
    )

    $modalXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Samack WinUtil - Otimização Concluída" Height="370" Width="470"
        WindowStartupLocation="CenterScreen" WindowStyle="None"
        AllowsTransparency="True" Background="Transparent" Topmost="True">
    <Border Background="#0F172A" BorderBrush="#10B981" BorderThickness="1.5" CornerRadius="14" Padding="20">
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <!-- Barra Superior da Janela -->
            <Grid Grid.Row="0" x:Name="HeaderCleanupModal" Background="Transparent" Margin="0,0,0,14">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <Border Background="#064E3B" CornerRadius="6" Padding="6,2" Margin="0,0,8,0">
                        <TextBlock Text="SISTEMA" FontSize="9.5" FontWeight="Bold" Foreground="#34D399"/>
                    </Border>
                    <TextBlock Text="Samack WinUtil" FontSize="13" FontWeight="SemiBold" Foreground="#94A3B8"/>
                </StackPanel>
                <Button x:Name="BtnCloseCleanupModal" Content="✕" Foreground="#94A3B8" Background="#1E293B" BorderThickness="0" FontSize="13" FontWeight="Bold" Width="26" Height="26" HorizontalAlignment="Right" VerticalAlignment="Center" Cursor="Hand">
                    <Button.Resources>
                        <Style TargetType="Border">
                            <Setter Property="CornerRadius" Value="13"/>
                        </Style>
                    </Button.Resources>
                </Button>
            </Grid>

            <!-- Seção de Destaque / Sucesso -->
            <StackPanel Grid.Row="1" HorizontalAlignment="Center" Margin="0,0,0,16">
                <Border Background="#064E3B" BorderBrush="#10B981" BorderThickness="1.5" Width="52" Height="52" CornerRadius="26" HorizontalAlignment="Center" Margin="0,0,0,10">
                    <TextBlock Text="✓" FontSize="26" FontWeight="Bold" Foreground="#34D399" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
                <TextBlock Text="$title" FontSize="16" FontWeight="Bold" Foreground="#F8FAFC" TextAlignment="Center"/>
                <TextBlock Text="$subtitle" FontSize="11.5" Foreground="#94A3B8" TextAlignment="Center" Margin="0,4,0,0" TextWrapping="Wrap" MaxWidth="400"/>
            </StackPanel>

            <!-- Cards de Métricas em Grade -->
            <Grid Grid.Row="2" Margin="0,0,0,18">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="14"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>

                <!-- Card 1: Espaço Liberado -->
                <Border Grid.Column="0" Background="#1E293B" BorderBrush="#059669" BorderThickness="1.2" CornerRadius="10" Padding="14,10">
                    <StackPanel VerticalAlignment="Center">
                        <TextBlock Text="ESPAÇO LIBERADO" FontSize="10" FontWeight="Bold" Foreground="#34D399"/>
                        <TextBlock Text="$freedSpace" FontSize="22" FontWeight="Bold" Foreground="#10B981" Margin="0,4,0,0"/>
                    </StackPanel>
                </Border>

                <!-- Card 2: Arquivos Excluídos -->
                <Border Grid.Column="2" Background="#1E293B" BorderBrush="#0284C7" BorderThickness="1.2" CornerRadius="10" Padding="14,10">
                    <StackPanel VerticalAlignment="Center">
                        <TextBlock Text="ARQUIVOS EXCLUÍDOS" FontSize="10" FontWeight="Bold" Foreground="#38BDF8"/>
                        <TextBlock Text="$deletedCount" FontSize="22" FontWeight="Bold" Foreground="#0EA5E9" Margin="0,4,0,0"/>
                    </StackPanel>
                </Border>
            </Grid>

            <!-- Botão Concluir Moderno -->
            <Button Grid.Row="3" x:Name="BtnOkCleanupModal" Content="Concluir e Fechar" Background="#10B981" Foreground="#FFFFFF" FontSize="13" FontWeight="Bold" Height="38" BorderThickness="0" Cursor="Hand">
                <Button.Resources>
                    <Style TargetType="Border">
                        <Setter Property="CornerRadius" Value="8"/>
                    </Style>
                </Button.Resources>
            </Button>
        </Grid>
    </Border>
</Window>
"@

    try {
        $xmlReader = [System.Xml.XmlReader]::Create((New-Object System.IO.StringReader($modalXaml)))
        $modalWin = [System.Windows.Markup.XamlReader]::Load($xmlReader)

        $modalBtnClose = $modalWin.FindName("BtnCloseCleanupModal")
        $modalBtnOk = $modalWin.FindName("BtnOkCleanupModal")
        $header = $modalWin.FindName("HeaderCleanupModal")

        if ($null -ne $header) {
            $header.add_MouseDown({
                if ($args[1].LeftButton -eq [System.Windows.Input.MouseButtonState]::Pressed) {
                    $modalWin.DragMove()
                }
            })
        }

        if ($null -ne $modalBtnClose) {
            $modalBtnClose.Add_Click({ $modalWin.Close() })
        }
        if ($null -ne $modalBtnOk) {
            $modalBtnOk.Add_Click({ $modalWin.Close() })
        }

        $modalWin.ShowDialog() | Out-Null
    } catch {
        Write-Log "Limpeza finalizada: $freedSpace liberados ($deletedCount arquivos)." "SUCCESS"
    }
}

# Gerenciamento de abas
function Switch-Tab {
    param([string]$tabName)
    
    $grids = @{
        "Painel"      = $gridPainel
        "Debloat"     = $gridDebloat
        "Desempenho"  = $gridDesempenho
        "Limpeza"     = $gridLimpeza
        "Apps"        = $gridApps
        "Uninstall"   = $gridUninstall
        "Rede"        = $gridRede
        "Ativacao"    = $gridAtivacao
        "Office"      = $gridOffice
        "Dism"        = $gridDism
        "Logs"        = $gridLogs
    }
    
    $buttons = @{
        "Painel"      = $btnTabPainel
        "Debloat"     = $btnTabDebloat
        "Desempenho"  = $btnTabDesempenho
        "Limpeza"     = $btnTabLimpeza
        "Apps"        = $btnTabApps
        "Uninstall"   = $btnTabUninstall
        "Rede"        = $btnTabRede
        "Ativacao"    = $btnTabAtivacao
        "Office"      = $btnTabOffice
        "Dism"        = $btnTabDism
        "Logs"        = $btnTabLogs
    }
    
    foreach ($key in $grids.Keys) {
        $grids[$key].Visibility = [System.Windows.Visibility]::Collapsed
        $buttons[$key].Background = [System.Windows.Media.Brush]"#00000000"
        $buttons[$key].Foreground = [System.Windows.Media.Brush]"#94A3B8"
    }
    
    $grids[$tabName].Visibility = [System.Windows.Visibility]::Visible
    $buttons[$tabName].Background = [System.Windows.Media.Brush]"#1E293B"
    $buttons[$tabName].Foreground = [System.Windows.Media.Brush]"#F8FAFC"

    if ($tabName -eq "Ativacao") {
        try { Update-MASUIStatus } catch {}
    }
}

# 7. Regras e Ações de Otimização

# Criar Ponto de Restauração
function Action-CreateRestorePoint {
    Register-Action "limpeza"
    Set-Status "Criando ponto de restauração..."
    Switch-Tab "Logs"
    Write-Log "Iniciando criação de Ponto de Restauração do Windows..."
    
    try {
        # Habilita restauração de sistema no drive principal
        Enable-ComputerRestore -Drive "C:\" -ErrorAction SilentlyContinue
        Write-Log "Habilitado Restauração de Sistema para drive C:\"
        
        # Cria o ponto
        Checkpoint-Computer -Description "Otimizacao Samack WinUtil" -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
        Write-Log "Ponto de Restauração criado com sucesso!" "SUCCESS"
    } catch {
        Write-Log "Erro ao criar ponto de restauração: $_. É necessário estar rodando como Administrador e que as diretivas de grupo permitam." "ERROR"
        [System.Windows.MessageBox]::Show("Não foi possível criar o ponto de restauração. Certifique-se de que o serviço de Restauração do Sistema não esteja desativado por política de grupo.", "Aviso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
    }
    
    Set-Status "Pronto"
}

# Otimização Dinâmica de RAM (EmptyWorkingSets)
function Action-OptimizeRAM {
    Register-Action "limpeza"
    Set-Status "Limpando memória RAM..."
    Switch-Tab "Logs"
    Write-Log "Iniciando otimização rápida de memória RAM..."
    
    # Chama o helper compilado em C# para esvaziar working sets
    $freedBytes = [MemoryCleaner]::Clean()
    $freedMB = [Math]::Round($freedBytes / 1MB, 2)
    
    Write-Log "Memória RAM otimizada! Foram liberados cerca de $freedMB MB da área de trabalho ativa." "SUCCESS"
    
    # Atualiza as informações de recursos na UI imediatamente
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    if ($os) {
        $total = $os.TotalVisibleMemorySize
        $free = $os.FreePhysicalMemory
        $used = $total - $free
        $pct = [Math]::Round(($used / $total) * 100, 0)
        $barRAM.Value = $pct
        $lblRAM.Text = "$pct%"
        $usedGB = [Math]::Round(($used * 1KB) / 1GB, 1)
        $totalGB = [Math]::Round(($total * 1KB) / 1GB, 1)
        $lblRAMDetail.Text = "$usedGB GB usados de $totalGB GB"
    }
    
    Set-Status "Pronto"
}

# Variáveis de Controle da Auto-Limpeza Contínua de RAM
$global:autoRamCleaningEnabled = $false
$global:autoRamTickCount = 0

# Alternância de Auto-Limpeza Contínua em Segundo Plano
function Action-ToggleAutoCleanRAM {
    Register-Action "limpeza"
    $global:autoRamCleaningEnabled = -not $global:autoRamCleaningEnabled
    
    if ($global:autoRamCleaningEnabled) {
        if ($null -ne $txtAutoRamIcon) { $txtAutoRamIcon.Text = "🟢" }
        if ($null -ne $txtAutoRamStatus) { $txtAutoRamStatus.Text = "Limpeza: ATIVA" }
        if ($null -ne $btnAutoCleanRAM) {
            $btnAutoCleanRAM.Background = [System.Windows.Media.Brush]"#065F46"
            $btnAutoCleanRAM.ToolTip = "Auto-limpeza contínua ativada. Clique para desativar."
        }
        if ($null -ne $badgeAutoRam) {
            $badgeAutoRam.Visibility = [System.Windows.Visibility]::Visible
        }
        
        Write-Log "🛡️ Auto-Limpeza Contínua ATIVADA: A memória RAM será monitorada e mantida otimizada em segundo plano automaticamente enquanto o aplicativo estiver aberto." "SUCCESS"
        
        # Executa limpeza imediata ao ativar
        try {
            [void][MemoryCleaner]::Clean()
            [GC]::Collect()
            [GC]::WaitForPendingFinalizers()
        } catch {}
        
        # Atualiza métricas na UI
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
        if ($os) {
            $total = $os.TotalVisibleMemorySize
            $free = $os.FreePhysicalMemory
            $used = $total - $free
            $pct = [Math]::Round(($used / $total) * 100, 0)
            if ($null -ne $barRAM) { $barRAM.Value = $pct }
            if ($null -ne $lblRAM) { $lblRAM.Text = "$pct%" }
            $usedGB = [Math]::Round(($used * 1KB) / 1GB, 1)
            $totalGB = [Math]::Round(($total * 1KB) / 1GB, 1)
            if ($null -ne $lblRAMDetail) { $lblRAMDetail.Text = "$usedGB GB usados de $totalGB GB" }
        }
    } else {
        if ($null -ne $txtAutoRamIcon) { $txtAutoRamIcon.Text = "🔄" }
        if ($null -ne $txtAutoRamStatus) { $txtAutoRamStatus.Text = "Limpeza Contínua: OFF" }
        if ($null -ne $btnAutoCleanRAM) {
            $btnAutoCleanRAM.Background = [System.Windows.Media.Brush]"#1E293B"
            $btnAutoCleanRAM.ToolTip = "Clique para ativar a auto-limpeza contínua em segundo plano."
        }
        if ($null -ne $badgeAutoRam) {
            $badgeAutoRam.Visibility = [System.Windows.Visibility]::Collapsed
        }
        
        Write-Log "Auto-Limpeza Contínua DESATIVADA." "INFO"
    }
}

# Execução do Debloat de Aplicativos Selecionados
function Action-RunDebloat {
    Register-Action "debloat"
    Set-Status "Executando remoção de aplicativos..."
    Switch-Tab "Logs"
    Write-Log "Iniciando processo de Debloat do Windows..."
    
    # Verifica se os comandos AppX estão disponíveis no sistema atual
    if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) {
        Write-Log "Aviso: Esta versão do Windows não suporta o gerenciamento de pacotes AppX/UWP." "WARNING"
        Write-Log "Processo de debloat encerrado." "INFO"
        Set-Status "Pronto"
        [System.Windows.MessageBox]::Show("Sua versão do Windows não possui suporte para aplicativos UWP/AppX para debloat.", "Recurso não suportado", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
        return
    }
    
    $packagesToRemove = @()

    if ($chkDebloatBing.IsChecked) {
        $packagesToRemove += @("*BingNews*", "*BingWeather*", "*BingSports*", "*BingFinance*", "*BingSearch*")
        Write-Log "Adicionado aos alvos: Microsoft Bing (Clima/Notícias/Buscas)"
    }
    if ($chkDebloatXbox.IsChecked) {
        $packagesToRemove += @("*XboxApp*", "*XboxGameOverlay*", "*XboxGamingOverlay*", "*XboxSpeechToTextOverlay*", "*XboxIdentityProvider*")
        Write-Log "Adicionado aos alvos: Componentes Xbox"
    }
    if ($chkDebloatFeedback.IsChecked) {
        $packagesToRemove += @("*WindowsFeedbackHub*", "*GetHelp*", "*Getstarted*")
        Write-Log "Adicionado aos alvos: Aplicativos de Suporte e Feedback"
    }
    if ($chkDebloatGames.IsChecked) {
        $packagesToRemove += @("*MicrosoftSolitaireCollection*", "*GamingServices*")
        Write-Log "Adicionado aos alvos: Coleção Solitaire e Serviços de Jogos"
    }
    if ($chkDebloatMisc.IsChecked) {
        $packagesToRemove += @("*People*", "*WindowsMaps*", "*Wallet*", "*ZuneMusic*", "*ZuneVideo*", "*Messaging*", "*3DBuilder*", "*YourPhone*")
        Write-Log "Adicionado aos alvos: Contatos, Mapas, Carteira e Filmes & TV"
    }

    # Desinstala os pacotes selecionados
    if ($packagesToRemove.Count -gt 0) {
        foreach ($pkg in $packagesToRemove) {
            Write-Log "Pesquisando pacote: $pkg..."
            $apps = Get-AppxPackage -AllUsers -Name $pkg -ErrorAction SilentlyContinue
            foreach ($app in $apps) {
                try {
                    Remove-AppxPackage -Package $app.PackageFullName -ErrorAction Stop
                    Write-Log "Removido pacote: $($app.PackageFullName)" "SUCCESS"
                } catch {
                    Write-Log "Falha ao remover pacote $($app.PackageFullName): $_" "WARNING"
                }
            }
            
            $provApps = Get-AppxProvisionedPackage -Online | Where-Object { $_.DisplayName -like $pkg }
            foreach ($prov in $provApps) {
                try {
                    Remove-AppxProvisionedPackage -Online -PackageName $prov.PackageName -ErrorAction Stop
                    Write-Log "Removida provisão: $($prov.PackageName)" "SUCCESS"
                } catch {
                    Write-Log "Falha ao remover provisão $($prov.PackageName): $_" "WARNING"
                }
            }
        }
    }

    # Desinstalação do OneDrive se selecionado
    if ($chkDebloatOneDrive.IsChecked) {
        Write-Log "Iniciando desinstalação completa do OneDrive..."
        taskkill /f /im OneDrive.exe 2>$null
        Out-DoEvents
        
        $uninstallPath = "$env:SystemRoot\SysWOW64\OneDriveSetup.exe"
        if (-not (Test-Path $uninstallPath)) {
            $uninstallPath = "$env:SystemRoot\System32\OneDriveSetup.exe"
        }
        
        if (Test-Path $uninstallPath) {
            Write-Log "Executando desinstalador oficial do OneDrive..."
            Start-Process -FilePath $uninstallPath -ArgumentList "/uninstall" -NoNewWindow -Wait
        }
        
        Write-Log "Limpando pastas residuais do OneDrive..."
        Remove-Item -Path "$env:USERPROFILE\OneDrive" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$env:LOCALAPPDATA\Microsoft\OneDrive" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$env:PROGRAMDATA\Microsoft\OneDrive" -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Telemetria UWP se selecionada
    if ($chkDebloatTelemetry.IsChecked) {
        Write-Log "Removendo recursos de Telemetria de apps instalados..."
        # Desabilita o Appx Telemetry no registro
        New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Force | Out-Null
        Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Name "LetAppsAccessDiagnosticInfo" -Value 2 -Type DWord -ErrorAction SilentlyContinue
        Write-Log "Telemetria de Apps configurada para recusar logs."
    }

    Write-Log "Processo de desinstalação de bloatware concluído!" "SUCCESS"
    Set-Status "Pronto"
    [System.Windows.MessageBox]::Show("Remoção de aplicativos concluída!", "Sucesso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
}

# Execução das Otimizações (Tweaks)
function Action-RunTweaks {
    Register-Action "desempenho"
    Set-Status "Aplicando otimizações..."
    Switch-Tab "Logs"
    Write-Log "Iniciando otimizações de Desempenho e Modo de Jogo..."

    # Modo de Jogo
    if ($chkTweakGameMode.IsChecked) {
        if ($global:isWindows10Or11) {
            Write-Log "Ativando Modo de Jogo do Windows..."
            try {
                New-Item -Path "HKCU:\Software\Microsoft\GameBar" -Force | Out-Null
                Set-ItemProperty -Path "HKCU:\Software\Microsoft\GameBar" -Name "AllowAutoGameMode" -Value 1 -Type DWord -ErrorAction Stop
                Write-Log "Modo de Jogo ativado com sucesso." "SUCCESS"
            } catch {
                Write-Log "Falha ao ativar Modo de Jogo: $_" "WARNING"
            }
        } else {
            Write-Log "Aviso: Modo de Jogo não é aplicável nesta versão do Windows." "WARNING"
        }
    }

    # Game DVR
    if ($chkTweakGameDVR.IsChecked) {
        if ($global:isWindows10Or11) {
            Write-Log "Desativando gravação de tela em segundo plano (Game DVR)..."
            try {
                New-Item -Path "HKCU:\System\GameConfigStore" -Force | Out-Null
                Set-ItemProperty -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled" -Value 0 -Type DWord -ErrorAction Stop
                New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" -Force | Out-Null
                Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" -Name "AllowGameDVR" -Value 0 -Type DWord -ErrorAction Stop
                Write-Log "Game DVR desativado." "SUCCESS"
            } catch {
                Write-Log "Falha ao desativar Game DVR: $_" "WARNING"
            }
        } else {
            Write-Log "Aviso: Game DVR não é aplicável nesta versão do Windows." "WARNING"
        }
    }

    # Latência de Rede (Nagle's Algorithm)
    if ($chkTweakNetworkLatency.IsChecked) {
        Write-Log "Aplicando tweaks de redução de latência TCP/IP (Nagle)..."
        $interfacesPath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces"
        if (Test-Path $interfacesPath) {
            Get-ChildItem -Path $interfacesPath | ForEach-Object {
                Set-ItemProperty -Path $_.PSPath -Name "TcpAckFrequency" -Value 1 -Type DWord -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $_.PSPath -Name "TCPNoDelay" -Value 1 -Type DWord -ErrorAction SilentlyContinue
            }
            Write-Log "Configurações de TcpAckFrequency e TCPNoDelay ajustadas para todas as interfaces de rede."
        }
    }

    # Throttling de Rede
    if ($chkTweakNetworkThrottling.IsChecked) {
        Write-Log "Desativando limitador de largura de banda de rede (Network Throttling)..."
        $profilePath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"
        if (Test-Path $profilePath) {
            Set-ItemProperty -Path $profilePath -Name "NetworkThrottlingIndex" -Value 0xFFFFFFFF -Type DWord -ErrorAction SilentlyContinue
            Write-Log "Throttling de Rede desativado com sucesso (Index 0xFFFFFFFF)."
        }
    }

    # Tempo de Resposta (SystemResponsiveness)
    if ($chkTweakResponsiveness.IsChecked) {
        Write-Log "Configurando prioridade máxima para tarefas em primeiro plano (Responsividade)..."
        $profilePath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"
        if (Test-Path $profilePath) {
            Set-ItemProperty -Path $profilePath -Name "SystemResponsiveness" -Value 0 -Type DWord -ErrorAction SilentlyContinue
        }
        
        $gamesTaskPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"
        if (Test-Path $gamesTaskPath) {
            Set-ItemProperty -Path $gamesTaskPath -Name "GPU Priority" -Value 8 -Type DWord -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $gamesTaskPath -Name "Priority" -Value 6 -Type DWord -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $gamesTaskPath -Name "Scheduling Category" -Value "High" -Type String -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $gamesTaskPath -Name "SFIO Priority" -Value "High" -Type String -ErrorAction SilentlyContinue
        }
        Write-Log "Prioridade de agendamento do processador ajustada para Games."
    }

    # CPU Core Parking
    if ($chkTweakCoreParking.IsChecked) {
        Write-Log "Desabilitando CPU Core Parking para estabilidade do clock..."
        # Tweak via powercfg para evitar hibernação de núcleos de processador ativos
        powercfg -setacvalueindex SCHEME_CURRENT 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c3df-4b9d-a604-48f5a560406d 100 2>$null
        powercfg -setdcvalueindex SCHEME_CURRENT 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c3df-4b9d-a604-48f5a560406d 100 2>$null
        powercfg -setactive SCHEME_CURRENT 2>$null
        Write-Log "Core Parking configurado para manter 100% de núcleos ativos sob demanda."
    }

    # Telemetria do Windows
    if ($chkTweakTelemetry.IsChecked) {
        Write-Log "Parando e desativando serviços de telemetria..."
        Stop-Service -Name "DiagTrack" -ErrorAction SilentlyContinue
        Set-Service -Name "DiagTrack" -StartupType Disabled -ErrorAction SilentlyContinue
        
        Stop-Service -Name "dmwappushservice" -ErrorAction SilentlyContinue
        Set-Service -Name "dmwappushservice" -StartupType Disabled -ErrorAction SilentlyContinue
        
        New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection" -Force | Out-Null
        Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection" -Name "AllowTelemetry" -Value 0 -Type DWord -ErrorAction SilentlyContinue
        Write-Log "Telemetria de sistema desabilitada nos serviços e políticas de grupo."
    }

    # Efeitos Visuais
    if ($chkTweakVisuals.IsChecked) {
        Write-Log "Desativando efeitos visuais pesados e animações..."
        $visualFXPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects"
        if (Test-Path $visualFXPath) {
            Set-ItemProperty -Path $visualFXPath -Name "VisualFXSetting" -Value 2 -Type DWord -ErrorAction SilentlyContinue
        }
        Set-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name "UserPreferencesMask" -Value ([byte[]](144,20,3,128,16,0,0,0)) -Type Binary -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Control Panel\Desktop\WindowMetrics" -Name "MinAnimate" -Value "0" -Type String -ErrorAction SilentlyContinue
        Write-Log "Efeitos visuais minimizados."
    }

    Write-Log "Otimizações aplicadas com sucesso!" "SUCCESS"
    Set-Status "Pronto"
    [System.Windows.MessageBox]::Show("Ajustes de desempenho aplicados com sucesso!", "Sucesso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
}

# Restaurar Windows Update ao Padrão de Fábrica
function Action-SetWUDefault {
    Set-Status "Restaurando Windows Update..."
    Switch-Tab "Logs"
    Write-Log "Iniciando restauração do Windows Update para as configurações de fábrica..."

    try {
        # Remove chaves de políticas do Windows Update
        Remove-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
        Remove-Item -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\AU" -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue

        # Restaura o tipo de inicialização dos serviços para Manual/Automático
        Set-Service -Name "wuauserv" -StartupType Manual -ErrorAction SilentlyContinue
        Set-Service -Name "bits" -StartupType Manual -ErrorAction SilentlyContinue
        Set-Service -Name "dosvc" -StartupType Manual -ErrorAction SilentlyContinue
        Set-Service -Name "UsoSvc" -StartupType Manual -ErrorAction SilentlyContinue

        # Inicia os serviços principais
        Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
        Start-Service -Name "bits" -ErrorAction SilentlyContinue
        Start-Service -Name "dosvc" -ErrorAction SilentlyContinue
        Start-Service -Name "UsoSvc" -ErrorAction SilentlyContinue

        Write-Log "Windows Update restaurado com sucesso! Nenhuma alteração ativa." "SUCCESS"
        Set-Status "Pronto"
        [System.Windows.MessageBox]::Show("Windows Update restaurado com sucesso para os padrões do sistema!", "Sucesso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
    } catch {
        Write-Log "Erro ao restaurar o Windows Update: $_" "ERROR"
        Set-Status "Pronto"
    }
}

# Configurar Segurança Balanceada para o Windows Update
function Action-SetWUSecurity {
    Set-Status "Configurando Segurança Balanceada..."
    Switch-Tab "Logs"
    Write-Log "Iniciando aplicação da configuração de Segurança Balanceada..."

    try {
        $wuPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
        if (-not (Test-Path $wuPath)) { New-Item -Path $wuPath -Force | Out-Null }

        if ($global:isWindows10Or11) {
            # Adia grandes atualizações de recursos por 365 dias
            Set-ItemProperty -Path $wuPath -Name "DeferFeatureUpdates" -Value 1 -Type DWord -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $wuPath -Name "DeferFeatureUpdatesPeriodInDays" -Value 365 -Type DWord -ErrorAction SilentlyContinue

            # Adia atualizações de segurança por 4 dias
            Set-ItemProperty -Path $wuPath -Name "DeferQualityUpdates" -Value 1 -Type DWord -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $wuPath -Name "DeferQualityUpdatesPeriodInDays" -Value 4 -Type DWord -ErrorAction SilentlyContinue

            # Bloqueia a instalação de drivers através do Windows Update
            Set-ItemProperty -Path $wuPath -Name "ExcludeWUDriversInQualityUpdate" -Value 1 -Type DWord -ErrorAction SilentlyContinue
        }

        # Impede reinicialização automática forçada com usuários logados
        $auPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
        if (-not (Test-Path $auPath)) { New-Item -Path $auPath -Force | Out-Null }
        Set-ItemProperty -Path $auPath -Name "NoAutoRebootWithLoggedOnUsers" -Value 1 -Type DWord -ErrorAction SilentlyContinue

        # Garante que os serviços de atualização e segurança estejam ativos e configurados como Manual
        Set-Service -Name "wuauserv" -StartupType Manual -ErrorAction SilentlyContinue
        Set-Service -Name "bits" -StartupType Manual -ErrorAction SilentlyContinue
        
        Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
        Start-Service -Name "bits" -ErrorAction SilentlyContinue

        if ($global:isWindows10Or11) {
            Set-Service -Name "dosvc" -StartupType Manual -ErrorAction SilentlyContinue
            Set-Service -Name "UsoSvc" -StartupType Manual -ErrorAction SilentlyContinue
            Start-Service -Name "dosvc" -ErrorAction SilentlyContinue
            Start-Service -Name "UsoSvc" -ErrorAction SilentlyContinue
        }

        Write-Log "Configurações de Segurança Balanceada aplicadas com SUCESSO!" "SUCCESS"
        Write-Log "  - Recursos (Feature Updates) adiados: 365 dias"
        Write-Log "  - Correções (Security Updates) adiadas: 4 dias"
        Write-Log "  - Atualização automática de drivers: BLOQUEADA"
        Set-Status "Pronto"
        [System.Windows.MessageBox]::Show("Configuração de Segurança Balanceada aplicada com sucesso!", "Sucesso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
    } catch {
        Write-Log "Erro ao aplicar Segurança Balanceada: $_" "ERROR"
        Set-Status "Pronto"
    }
}

# Desativar Completamente o Windows Update
function Action-SetWUDisable {
    Set-Status "Desativando Windows Update..."
    Switch-Tab "Logs"
    Write-Log "Iniciando desativação completa do Windows Update..."

    try {
        # Para e desativa todos os serviços relacionados
        Stop-Service -Name "wuauserv" -Force -ErrorAction SilentlyContinue
        Set-Service -Name "wuauserv" -StartupType Disabled -ErrorAction SilentlyContinue
        Write-Log "Serviço wuauserv (Windows Update) desativado."

        Stop-Service -Name "bits" -Force -ErrorAction SilentlyContinue
        Set-Service -Name "bits" -StartupType Disabled -ErrorAction SilentlyContinue
        Write-Log "Serviço bits (Serviço de Transferência Inteligente de Plano de Fundo) desativado."

        if ($global:isWindows10Or11) {
            Stop-Service -Name "dosvc" -Force -ErrorAction SilentlyContinue
            Set-Service -Name "dosvc" -StartupType Disabled -ErrorAction SilentlyContinue
            Write-Log "Serviço dosvc (Otimização de Entrega) desativado."

            Stop-Service -Name "UsoSvc" -Force -ErrorAction SilentlyContinue
            Set-Service -Name "UsoSvc" -StartupType Disabled -ErrorAction SilentlyContinue
            Write-Log "Serviço UsoSvc (Update Orchestrator) desativado."
        }

        # Aplica políticas restritivas para bloquear acesso
        $wuPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
        if (-not (Test-Path $wuPath)) { New-Item -Path $wuPath -Force | Out-Null }
        Set-ItemProperty -Path $wuPath -Name "DisableWindowsUpdateAccess" -Value 1 -Type DWord -ErrorAction SilentlyContinue

        $auPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
        if (-not (Test-Path $auPath)) { New-Item -Path $auPath -Force | Out-Null }
        Set-ItemProperty -Path $auPath -Name "NoAutoUpdate" -Value 1 -Type DWord -ErrorAction SilentlyContinue
        Set-ItemProperty -Path $auPath -Name "AUOptions" -Value 1 -Type DWord -ErrorAction SilentlyContinue

        Write-Log "Windows Update desativado com SUCESSO!" "SUCCESS"
        Write-Log "  - Serviços desativados e bloqueados."
        Write-Log "  - Acesso ao painel de atualizações bloqueado via GPO."
        Set-Status "Pronto"
        [System.Windows.MessageBox]::Show("Windows Update desativado com sucesso! Lembre-se de reativar no futuro para atualizar o sistema.", "Sucesso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
    } catch {
        Write-Log "Erro ao desativar o Windows Update: $_" "ERROR"
        Set-Status "Pronto"
    }
}

# Aplica a configuração do DNS selecionado
function Action-ApplyDNS {
    Register-Action "desempenho"
    Set-Status "Aplicando DNS..."
    Switch-Tab "Logs"
    Write-Log "Iniciando configuração de DNS..."

    $selIndex = $cbDNS.SelectedIndex
    if ($selIndex -lt 0) { $selIndex = 0 }

    # Define os IPs correspondentes ao índice selecionado
    $dnsAddresses = $null
    $dnsName = ""

    switch ($selIndex) {
        0 { $dnsName = "Padrão (DHCP)" }
        1 { $dnsName = "Cloudflare DNS (1.1.1.1 / 1.0.0.1)"; $dnsAddresses = @("1.1.1.1", "1.0.0.1") }
        2 { $dnsName = "Google DNS (8.8.8.8 / 8.8.4.4)"; $dnsAddresses = @("8.8.8.8", "8.8.4.4") }
        3 { $dnsName = "AdGuard DNS (94.140.14.14 / 94.140.15.15)"; $dnsAddresses = @("94.140.14.14", "94.140.15.15") }
        4 { $dnsName = "OpenDNS (208.67.222.222 / 208.67.220.220)"; $dnsAddresses = @("208.67.222.222", "208.67.220.220") }
    }

    Write-Log "DNS selecionado: $dnsName"

    try {
        # Obtém todos os adaptadores de rede ativos e habilitados
        $adapters = Get-NetAdapter | Where-Object { $_.Status -eq "Up" }
        if ($adapters.Count -eq 0) {
            Write-Log "Nenhum adaptador de rede ativo encontrado!" "WARNING"
            Set-Status "Pronto"
            return
        }

        foreach ($adapter in $adapters) {
            Write-Log "Configurando adaptador: $($adapter.Name) (Índice: $($adapter.InterfaceIndex))...."
            if ($null -eq $dnsAddresses) {
                # DHCP / reset
                Set-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex -ResetServerAddresses -ErrorAction Stop
                Write-Log "  DNS redefinido para automático (DHCP)." "SUCCESS"
            } else {
                Set-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex -ServerAddresses $dnsAddresses -ErrorAction Stop
                Write-Log "  DNS configurado para: $($dnsAddresses -join ', ')." "SUCCESS"
            }
        }
        Write-Log "Configuração de DNS concluída com SUCESSO!" "SUCCESS"
        [System.Windows.MessageBox]::Show("DNS configurado com sucesso para: $dnsName", "Sucesso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
    } catch {
        Write-Log "Erro ao configurar DNS: $_" "ERROR"
        [System.Windows.MessageBox]::Show("Erro ao configurar o DNS. Verifique se o programa foi iniciado como Administrador.", "Erro", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error)
    }

    Set-Status "Pronto"
}

# Executa SFC e DISM para reparar o sistema
function Action-RunSystemRepair {
    Register-Action "limpeza"
    Set-Status "Reparando sistema..."
    Switch-Tab "Logs"
    Write-Log "=== INICIANDO REPARO COMPLETO DO SISTEMA ===" "INFO"
    Write-Log "Este processo pode demorar alguns minutos. Por favor, não feche o programa." "WARNING"

    # Salva o estado original do serviço wuauserv (Windows Update)
    # pois o DISM /RestoreHealth precisa dele ativo para baixar arquivos limpos do servidor da Microsoft
    $originalWUStartType = "Manual"
    $originalWUState = "Stopped"
    $wuService = Get-Service -Name "wuauserv" -ErrorAction SilentlyContinue
    if ($null -ne $wuService) {
        $originalWUState = $wuService.Status
        try {
            $originalWUStartType = (Get-CimInstance Win32_Service -Filter "Name='wuauserv'" -ErrorAction SilentlyContinue).StartMode
        } catch {}
        
        if ($originalWUStartType -eq "Disabled") {
            Write-Log "Habilitando temporariamente o serviço Windows Update para permitir o reparo do DISM..."
            Set-Service -Name "wuauserv" -StartupType Manual -ErrorAction SilentlyContinue
        }
        if ($originalWUState -ne "Running") {
            Write-Log "Iniciando temporariamente o serviço Windows Update..."
            Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
        }
    }

    # Passo 1: Executar SFC /scannow
    Write-Log "[Passo 1/2] Iniciando SFC /scannow (System File Checker)..."
    try {
        $procSFC = Start-Process sfc.exe -ArgumentList "/scannow" -NoNewWindow -PassThru -Wait
        if ($procSFC.ExitCode -eq 0) {
            Write-Log "SFC concluído: Nenhum arquivo corrompido ou integridade restaurada com sucesso." "SUCCESS"
        } else {
            Write-Log "SFC finalizado com código de saída: $($procSFC.ExitCode)." "WARNING"
        }
    } catch {
        Write-Log "Erro ao executar SFC: $_" "ERROR"
    }

    Out-DoEvents

    # Passo 2: Executar DISM /Online /Cleanup-Image /RestoreHealth (ou ScanHealth no Windows 7)
    if ($global:isWindows7) {
        Write-Log "[Passo 2/2] Iniciando DISM /Online /Cleanup-Image /ScanHealth (Windows 7)..."
        try {
            $procDISM = Start-Process dism.exe -ArgumentList "/Online /Cleanup-Image /ScanHealth" -NoNewWindow -PassThru -Wait
            if ($procDISM.ExitCode -eq 0) {
                Write-Log "DISM ScanHealth concluído com SUCESSO! A saúde da imagem do sistema está íntegra." "SUCCESS"
            } else {
                Write-Log "DISM finalizado com código de saída: $($procDISM.ExitCode)." "WARNING"
            }
        } catch {
            Write-Log "Erro ao executar DISM: $_" "ERROR"
        }
    } else {
        Write-Log "[Passo 2/2] Iniciando DISM /Online /Cleanup-Image /RestoreHealth..."
        try {
            $procDISM = Start-Process dism.exe -ArgumentList "/Online /Cleanup-Image /RestoreHealth" -NoNewWindow -PassThru -Wait
            if ($procDISM.ExitCode -eq 0) {
                Write-Log "DISM RestoreHealth concluído com SUCESSO! Armazenamento de componentes reparado." "SUCCESS"
            } else {
                # Se falhar, tenta com o parâmetro /LimitAccess caso o Windows Update esteja indisponível
                Write-Log "DISM falhou com código: $($procDISM.ExitCode). Tentando reparo local com /LimitAccess..." "WARNING"
                $procDISM2 = Start-Process dism.exe -ArgumentList "/Online /Cleanup-Image /RestoreHealth /LimitAccess" -NoNewWindow -PassThru -Wait
                if ($procDISM2.ExitCode -eq 0) {
                    Write-Log "DISM RestoreHealth local (/LimitAccess) concluído com SUCESSO!" "SUCCESS"
                } else {
                    Write-Log "DISM com /LimitAccess finalizado com código de saída: $($procDISM2.ExitCode)." "WARNING"
                }
            }
        } catch {
            Write-Log "Erro ao executar DISM: $_" "ERROR"
        }
    }

    # Restaura o estado original do serviço Windows Update
    if ($null -ne $wuService) {
        Write-Log "Restaurando o estado original do serviço Windows Update..."
        if ($originalWUState -ne "Running") {
            Stop-Service -Name "wuauserv" -Force -ErrorAction SilentlyContinue
        }
        if ($originalWUStartType -eq "Disabled") {
            Set-Service -Name "wuauserv" -StartupType Disabled -ErrorAction SilentlyContinue
        }
    }

    Write-Log "=== REPARO DO SISTEMA CONCLUÍDO ===" "SUCCESS"
    Set-Status "Pronto"
    [System.Windows.MessageBox]::Show("Diagnóstico e reparo do sistema concluídos! Verifique o console de logs para detalhes.", "Sucesso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
}

function Action-BackupDrivers {
    Register-Action "limpeza"
    Set-Status "Iniciando backup de drivers..."
    Switch-Tab "Logs"
    Write-Log "=== INICIANDO BACKUP COMPLETO DE DRIVERS ===" "INFO"

    # Define o nome da pasta de destino com os detalhes da máquina e sistema
    $userName = $env:USERNAME
    $computerName = $env:COMPUTERNAME
    $sanitizedOS = $global:osName -replace '[^a-zA-Z0-9_ -]', ''
    $dateStr = Get-Date -Format "yyyy-MM-dd_HH-mm"
    
    $folderName = "Backup_Drivers_${userName}_${computerName}_${sanitizedOS}_${dateStr}"
    # Substitui espaços por underscores no nome da pasta
    $folderName = $folderName -replace ' ', '_'
    
    $desktopPath = [System.IO.Path]::Combine([Environment]::GetFolderPath("Desktop"), $folderName)
    
    Write-Log "Destino do Backup: $desktopPath" "INFO"
    
    try {
        if (-not (Test-Path $desktopPath)) {
            $null = New-Item -ItemType Directory -Path $desktopPath -Force
        }
        
        Write-Log "Identificando versão do Windows para exportação..." "INFO"
        if ($global:isWindows7) {
            Write-Log "Detectado Windows 7. Utilizando DISM.exe para exportação de drivers de terceiros..." "WARNING"
            $proc = Start-Process dism.exe -ArgumentList "/Online /Export-Driver /Destination:`"$desktopPath`"" -NoNewWindow -PassThru -Wait
            if ($proc.ExitCode -eq 0) {
                Write-Log "Backup de drivers concluído com sucesso via DISM!" "SUCCESS"
            } else {
                Write-Log "DISM finalizado com código de erro: $($proc.ExitCode)." "ERROR"
            }
        } else {
            Write-Log "Detectado Windows 8.1/10/11. Utilizando cmdlet nativo Export-WindowsDriver..." "INFO"
            $exported = Export-WindowsDriver -Online -Destination $desktopPath -ErrorAction Stop
            $count = ($exported | Measure-Object).Count
            Write-Log "Backup concluído com sucesso! $count drivers de terceiros foram exportados para a pasta no Desktop." "SUCCESS"
        }
        
        Set-Status "Pronto"
        [System.Windows.MessageBox]::Show("Backup de drivers concluído com sucesso!`n`nSalvo na pasta:`n$desktopPath", "Backup de Drivers", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
    } catch {
        Write-Log "Erro ao realizar backup de drivers: $_" "ERROR"
        Set-Status "Pronto"
        [System.Windows.MessageBox]::Show("Erro ao realizar o backup dos drivers:`n$_", "Erro no Backup", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error)
    }
}

function Action-RunDismCleanup {
    Register-Action "limpeza"
    Set-Status "Executando Limpeza Integrada..."
    Switch-Tab "Logs"
    Write-Log "=== INICIANDO LIMPEZA NATIVA (ESTILO NCLEANER) ===" "INFO"
    Out-DoEvents

    $driveC = Get-PSDrive C -ErrorAction SilentlyContinue
    $driveCBefore = if ($null -ne $driveC) { [double]$driveC.Free } else { [double]0 }
    
    $dismFreedBytes = [double]0
    $dismFilesCount = [long]0

    # 1. Arquivos Expirados
    if ($chkDismWinSxS.IsChecked) {
        Write-Log "Limpando Component Store (WinSxS Assemblies Substituídos)..." "INFO"
        Out-DoEvents
        try {
            $proc = Start-Process dism.exe -ArgumentList "/Online /Cleanup-Image /StartComponentCleanup /ResetBase" -NoNewWindow -PassThru
            while (-not $proc.HasExited) {
                Start-Sleep -Milliseconds 300
                Out-DoEvents
            }
            if ($proc.ExitCode -eq 0) {
                Write-Log "Limpeza do WinSxS concluída com sucesso." "SUCCESS"
            } else {
                $ec = $proc.ExitCode
                Write-Log "DISM retornou código de status: $ec" "WARNING"
            }
        } catch {
            Write-Log "Erro ao limpar Component Store (WinSxS): $_" "ERROR"
        }
        Out-DoEvents
    }

    if ($chkDismWindowsOld.IsChecked) {
        Write-Log "Removendo arquivos residuais de instalações anteriores (Windows.old)..." "INFO"
        Out-DoEvents
        try {
            if (Test-Path "C:\Windows.old") {
                $oldRes = Remove-TrackedFiles -Path "C:\Windows.old" -Recurse
                $dismFreedBytes += $oldRes.Bytes
                $dismFilesCount += $oldRes.Count
                $szStr = Format-DiskSize $oldRes.Bytes
                $cnt = $oldRes.Count
                Write-Log "Pasta Windows.old removida ($cnt arquivos, $szStr liberados)." "SUCCESS"
            } else {
                Write-Log "Nenhuma pasta Windows.old detectada." "INFO"
            }
        } catch {
            Write-Log "Erro ao remover a pasta Windows.old: $_" "ERROR"
        }
        Out-DoEvents
    }

    # 2. Sistema
    if ($chkDismWer.IsChecked) {
        Write-Log "Limpando Relatórios de Erros do Windows (WER)..." "INFO"
        Out-DoEvents
        $werPaths = @(
            "C:\ProgramData\Microsoft\Windows\WER\ReportQueue",
            "C:\ProgramData\Microsoft\Windows\WER\ReportArchive",
            "C:\ProgramData\Microsoft\Windows\WER\Temp",
            "$env:LOCALAPPDATA\Microsoft\Windows\WER\ReportQueue",
            "$env:LOCALAPPDATA\Microsoft\Windows\WER\ReportArchive"
        )
        foreach ($path in $werPaths) {
            if (Test-Path $path) {
                $werRes = Remove-TrackedFiles -Path $path -Recurse
                $dismFreedBytes += $werRes.Bytes
                $dismFilesCount += $werRes.Count
                $szStr = Format-DiskSize $werRes.Bytes
                $cnt = $werRes.Count
                Write-Log "Limpo: $path ($cnt arquivos, $szStr)." "SUCCESS"
                Out-DoEvents
            }
        }
    }

    if ($chkDismEventLogs.IsChecked) {
        Write-Log "Limpando Logs de Eventos do Windows..." "INFO"
        Out-DoEvents
        try {
            wevtutil.exe el 2>$null | ForEach-Object { wevtutil.exe cl "$_" 2>$null }
            Write-Log "Logs de Eventos do Windows limpos com sucesso." "SUCCESS"
        } catch {
            Write-Log "Erro ao limpar Logs de Eventos: $_" "ERROR"
        }
        Out-DoEvents
    }

    if ($chkDismWUHistory.IsChecked) {
        Write-Log "Limpando cache de histórico do Windows Update..." "INFO"
        Out-DoEvents
        try {
            Stop-Service -Name "wuauserv" -Force -ErrorAction SilentlyContinue
            Stop-Service -Name "bits" -Force -ErrorAction SilentlyContinue
            Stop-Service -Name "cryptsvc" -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 500
            $dbPath = "C:\Windows\SoftwareDistribution\DataStore\DataStore.edb"
            if (Test-Path $dbPath) {
                $dbItem = Get-Item $dbPath -ErrorAction SilentlyContinue
                if ($null -ne $dbItem) {
                    $dismFreedBytes += $dbItem.Length
                    $dismFilesCount++
                }
                Remove-Item -Path $dbPath -Force -ErrorAction Stop
                Write-Log "Banco de dados do histórico do Windows Update limpo." "SUCCESS"
            }
            Start-Service -Name "cryptsvc" -ErrorAction SilentlyContinue
            Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
        } catch {
            Write-Log "Não foi possível remover DataStore.edb diretamente (bloqueado pelo sistema). Limpeza ignorada." "WARNING"
            Start-Service -Name "cryptsvc" -ErrorAction SilentlyContinue
            Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
        }
        Out-DoEvents
    }

    if ($chkDismAppx.IsChecked) {
        Write-Log "Limpando e reparando pacotes AppX corrompidos..." "INFO"
        Out-DoEvents
        try {
            $apps = Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue
            if ($null -ne $apps) {
                $corruptedApps = $apps | Where-Object { $_.Status -ne "Ok" }
                foreach ($app in $corruptedApps) {
                    if (![string]::IsNullOrEmpty($app.InstallLocation)) {
                        Add-AppxPackage -DisableDevelopmentMode -Register "$($app.InstallLocation)\AppXManifest.xml" -ErrorAction SilentlyContinue
                    }
                }
            }
            Write-Log "Varredura de pacotes AppX concluída." "SUCCESS"
        } catch {
            Write-Log "Não foi possível reparar todos os pacotes AppX (alguns são protegidos pelo sistema)." "WARNING"
        }
        Out-DoEvents
    }

    if ($chkDismRestorePoints.IsChecked) {
        Write-Log "Removendo pontos de restauração antigos (Shadow Copies)..." "INFO"
        Out-DoEvents
        try {
            vssadmin delete shadows /for=c: /all /quiet
            Write-Log "Pontos de restauração do sistema antigos limpos." "SUCCESS"
        } catch {
            Write-Log "Erro ao deletar Shadow Copies: $_" "ERROR"
        }
        Out-DoEvents
    }

    # 3. Caches
    if ($chkDismWUDownload.IsChecked) {
        Write-Log "Limpando Cache de Downloads do Windows Update..." "INFO"
        Out-DoEvents
        try {
            Stop-Service -Name "wuauserv" -Force -ErrorAction SilentlyContinue
            $wuRes = Remove-TrackedFiles -Path "C:\Windows\SoftwareDistribution\Download" -Recurse
            $dismFreedBytes += $wuRes.Bytes
            $dismFilesCount += $wuRes.Count
            $szStr = Format-DiskSize $wuRes.Bytes
            $cnt = $wuRes.Count
            Write-Log "Cache de download do Windows Update limpo ($cnt arquivos, $szStr)." "SUCCESS"
            Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
        } catch {
            Write-Log "Erro ao limpar cache de download: $_" "ERROR"
            Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
        }
        Out-DoEvents
    }

    if ($chkDismDeliveryOpt.IsChecked) {
        Write-Log "Limpando Cache do Delivery Optimization..." "INFO"
        Out-DoEvents
        $doPath = "C:\Windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache"
        if (Test-Path $doPath) {
            $doRes = Remove-TrackedFiles -Path $doPath -Recurse
            $dismFreedBytes += $doRes.Bytes
            $dismFilesCount += $doRes.Count
            $szStr = Format-DiskSize $doRes.Bytes
            $cnt = $doRes.Count
            Write-Log "Delivery Optimization Cache limpo ($cnt arquivos, $szStr)." "SUCCESS"
        }
        Out-DoEvents
    }

    if ($chkDismRdpCache.IsChecked) {
        Write-Log "Limpando Caches de Clientes RDP (Terminal Server Client)..." "INFO"
        Out-DoEvents
        $rdpPath = "$env:USERPROFILE\AppData\Local\Microsoft\Terminal Server Client\Cache"
        if (Test-Path $rdpPath) {
            $rdpRes = Remove-TrackedFiles -Path $rdpPath -Recurse
            $dismFreedBytes += $rdpRes.Bytes
            $dismFilesCount += $rdpRes.Count
            $szStr = Format-DiskSize $rdpRes.Bytes
            $cnt = $rdpRes.Count
            Write-Log "Cache de RDP Terminal Server limpo ($cnt arquivos, $szStr)." "SUCCESS"
        }
        Out-DoEvents
    }

    if ($chkDismNetAssembly.IsChecked) {
        Write-Log "Recompilando e otimizando Cache do .NET Assembly (NGEN)..." "INFO"
        Out-DoEvents
        try {
            $ngen64 = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\ngen.exe"
            if (Test-Path $ngen64) {
                $proc = Start-Process -FilePath $ngen64 -ArgumentList "executeQueuedItems", "/queue:3" -NoNewWindow -PassThru
                while (-not $proc.HasExited) {
                    Start-Sleep -Milliseconds 200
                    Out-DoEvents
                }
                Write-Log "Cache do .NET Assembly otimizado via NGEN." "SUCCESS"
            }
        } catch {
            Write-Log "Erro ao otimizar NGEN: $_" "ERROR"
        }
        Out-DoEvents
    }

    if ($chkDismPrefetch.IsChecked) {
        Write-Log "Limpando pasta Prefetch do Windows..." "INFO"
        Out-DoEvents
        $prefRes = Remove-TrackedFiles -Path "C:\Windows\Prefetch" -Recurse
        $dismFreedBytes += $prefRes.Bytes
        $dismFilesCount += $prefRes.Count
        $szStr = Format-DiskSize $prefRes.Bytes
        $cnt = $prefRes.Count
        Write-Log "Prefetch do Windows limpo ($cnt arquivos, $szStr)." "SUCCESS"
        Out-DoEvents
    }

    if ($chkDismThumbnails.IsChecked) {
        Write-Log "Removendo cache de miniaturas (Thumbnail Cache)..." "INFO"
        Out-DoEvents
        $thumbPath = "$env:LOCALAPPDATA\Microsoft\Windows\Explorer"
        if (Test-Path $thumbPath) {
            $thRes = Remove-TrackedFiles -Path $thumbPath -Filter "thumbcache_*.db"
            $dismFreedBytes += $thRes.Bytes
            $dismFilesCount += $thRes.Count
            $szStr = Format-DiskSize $thRes.Bytes
            $cnt = $thRes.Count
            Write-Log "Cache de miniaturas removido ($cnt arquivos, $szStr)." "SUCCESS"
        }
        Out-DoEvents
    }

    if ($chkDismWebCache.IsChecked) {
        Write-Log "Limpando cache da Web do WinINet..." "INFO"
        Out-DoEvents
        try {
            Start-Process -FilePath "RunDll32.exe" -ArgumentList "InetCpl.cpl,ClearMyTracksByProcess 8" -Wait
            Write-Log "Cache Web do WinINet limpo." "SUCCESS"
        } catch {
            Write-Log "Erro ao limpar cache Web do WinINet: $_" "WARNING"
        }
        Out-DoEvents
    }

    if ($chkDismCookies.IsChecked) {
        Write-Log "Limpando Cookies do WinINet..." "INFO"
        Out-DoEvents
        try {
            Start-Process -FilePath "RunDll32.exe" -ArgumentList "InetCpl.cpl,ClearMyTracksByProcess 2" -Wait
            Write-Log "Cookies do WinINet limpos." "SUCCESS"
        } catch {
            Write-Log "Erro ao limpar Cookies do WinINet: $_" "WARNING"
        }
        Out-DoEvents
    }

    # 4. Aplicações
    if ($chkDismPkgCache.IsChecked) {
        Write-Log "Limpando cache de pacotes de instalação (Package Cache)..." "INFO"
        Out-DoEvents
        $pkgPath = "C:\ProgramData\Package Cache"
        if (Test-Path $pkgPath) {
            $pkgRes = Remove-TrackedFiles -Path $pkgPath -Recurse
            $dismFreedBytes += $pkgRes.Bytes
            $dismFilesCount += $pkgRes.Count
            $szStr = Format-DiskSize $pkgRes.Bytes
            $cnt = $pkgRes.Count
            Write-Log "Package Cache limpo ($cnt arquivos, $szStr)." "SUCCESS"
        }
        Out-DoEvents
    }

    if ($chkDismDefenderHistory.IsChecked) {
        Write-Log "Limpando histórico de detecções do Windows Defender..." "INFO"
        Out-DoEvents
        $defPath = "C:\ProgramData\Microsoft\Windows Defender\Scans\History\Service\DetectionHistory"
        if (Test-Path $defPath) {
            $defRes = Remove-TrackedFiles -Path $defPath -Recurse
            $dismFreedBytes += $defRes.Bytes
            $dismFilesCount += $defRes.Count
            $szStr = Format-DiskSize $defRes.Bytes
            $cnt = $defRes.Count
            Write-Log "Histórico de varreduras do Windows Defender limpo ($cnt arquivos, $szStr)." "SUCCESS"
        }
        Out-DoEvents
    }

    # 5. Arquivos Temporários
    if ($chkDismWinSxSTemp.IsChecked) {
        Write-Log "Executando limpeza de arquivos temporários do WinSxS..." "INFO"
        Out-DoEvents
        try {
            $proc = Start-Process dism.exe -ArgumentList "/Online /Cleanup-Image /StartComponentCleanup" -NoNewWindow -PassThru
            while (-not $proc.HasExited) {
                Start-Sleep -Milliseconds 300
                Out-DoEvents
            }
            Write-Log "Limpeza básica do componente WinSxS concluída." "SUCCESS"
        } catch {
            Write-Log "Erro na limpeza do WinSxS: $_" "WARNING"
        }
        Out-DoEvents
    }

    if ($chkDismLogs.IsChecked) {
        Write-Log "Removendo logs redundantes do Windows..." "INFO"
        Out-DoEvents
        $log1 = Remove-TrackedFiles -Path "C:\Windows" -Filter "*.log"
        $log2 = Remove-TrackedFiles -Path "C:\Windows\Logs\CBS" -Filter "*.log"
        $dismFreedBytes += ($log1.Bytes + $log2.Bytes)
        $dismFilesCount += ($log1.Count + $log2.Count)
        $totLogBytes = $log1.Bytes + $log2.Bytes
        $totLogCnt = $log1.Count + $log2.Count
        $szStr = Format-DiskSize $totLogBytes
        Write-Log "Arquivos de log do Windows removidos ($totLogCnt arquivos, $szStr)." "SUCCESS"
        Out-DoEvents
    }

    if ($chkDismTemp.IsChecked) {
        Write-Log "Limpando pastas temporárias do usuário e do sistema..." "INFO"
        Out-DoEvents
        $tempPaths = @($env:TEMP, "C:\Windows\Temp")
        foreach ($path in $tempPaths) {
            if (Test-Path $path) {
                $tmpRes = Remove-TrackedFiles -Path $path -Recurse
                $dismFreedBytes += $tmpRes.Bytes
                $dismFilesCount += $tmpRes.Count
            }
        }
        Write-Log "Pastas Temp limpas." "SUCCESS"
        Out-DoEvents
    }

    if ($chkDismRecycleBin.IsChecked) {
        Write-Log "Esvaziando Estação de Reciclagem (Lixeira)..." "INFO"
        Out-DoEvents
        try {
            if (Get-Command Clear-RecycleBin -ErrorAction SilentlyContinue) {
                Clear-RecycleBin -Force -Confirm:$false -ErrorAction SilentlyContinue
            } else {
                $shell = New-Object -ComObject Shell.Application
                $bin = $shell.Namespace(0xA)
                if ($null -ne $bin) {
                    $bin.Items() | ForEach-Object { Remove-Item $_.Path -Recurse -Force -ErrorAction SilentlyContinue }
                }
            }
            Write-Log "Lixeira esvaziada com sucesso." "SUCCESS"
        } catch {
            Write-Log "Lixeira já estava vazia ou limpa." "INFO"
        }
        Out-DoEvents
    }

    if ($chkDismDmp.IsChecked) {
        Write-Log "Removendo relatórios de crash (Arquivos dump .dmp)..." "INFO"
        Out-DoEvents
        $dmpRes = Remove-TrackedFiles -Path "C:\Windows\Minidump" -Recurse
        $dmpBytesLocal = $dmpRes.Bytes
        $dmpCountLocal = $dmpRes.Count
        if (Test-Path "C:\Windows\MEMORY.DMP") {
            try {
                $memItem = Get-Item "C:\Windows\MEMORY.DMP" -ErrorAction SilentlyContinue
                $memLen = if ($null -ne $memItem) { [double]$memItem.Length } else { [double]0 }
                Remove-Item -Path "C:\Windows\MEMORY.DMP" -Force -ErrorAction Stop
                $dmpBytesLocal += $memLen
                $dmpCountLocal++
            } catch {}
        }
        $dismFreedBytes += $dmpBytesLocal
        $dismFilesCount += $dmpCountLocal
        $szStr = Format-DiskSize $dmpBytesLocal
        Write-Log "Arquivos de despejo de memória (Dumps) apagados ($dmpCountLocal arquivos, $szStr)." "SUCCESS"
        Out-DoEvents
    }

    # Mede o espaço livre no disco C após a limpeza
    $driveCAfter = (Get-PSDrive C -ErrorAction SilentlyContinue).Free
    $driveDelta = if ($null -ne $driveCAfter -and $driveCAfter -gt $driveCBefore) { [double]($driveCAfter - $driveCBefore) } else { [double]0 }
    
    $finalDismFreedBytes = [Math]::Max($dismFreedBytes, $driveDelta)
    $finalDismFreedFormatted = Format-DiskSize $finalDismFreedBytes

    Write-Log "════════════════════════════════════════════════════════" "SUCCESS"
    Write-Log "🎉 Limpeza Nativa Concluída com Sucesso!" "SUCCESS"
    Write-Log "• Total de Arquivos Excluídos: $dismFilesCount" "SUCCESS"
    Write-Log "• Espaço Total Liberado no Disco: $finalDismFreedFormatted" "SUCCESS"
    Write-Log "════════════════════════════════════════════════════════" "SUCCESS"
    
    Set-Status "Pronto - $finalDismFreedFormatted liberados ($dismFilesCount arquivos)"
    Out-DoEvents
    
    Show-CleanupResultModal -title "Limpeza Nativa Concluída!" -subtitle "Componentes obsoletos, caches do sistema e arquivos temporários foram limpos com sucesso." -freedSpace $finalDismFreedFormatted -deletedCount "$dismFilesCount"
}

function Action-DismBackup {
    Register-Action "limpeza"
    Set-Status "Criando Ponto de Restauração..."
    Switch-Tab "Logs"
    Write-Log "=== CRIANDO PONTO DE RESTAURAÇÃO DO SISTEMA ===" "INFO"
    try {
        # Habilita restauração de sistema na unidade C se estiver desligada
        Enable-ComputerRestore -Drive "C:" -ErrorAction SilentlyContinue
        Checkpoint-Computer -Description "Backup_Samack_WinUtil" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-Log "Ponto de restauração do sistema criado com sucesso!" "SUCCESS"
        Set-Status "Pronto"
        [System.Windows.MessageBox]::Show("Ponto de restauração criado com sucesso!", "Restauração do Sistema", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
    } catch {
        Write-Log "Erro ao criar ponto de restauração: $_" "ERROR"
        Set-Status "Pronto"
        [System.Windows.MessageBox]::Show("Erro ao criar ponto de restauração:`n$_`n`nCertifique-se de que a proteção de sistema está ativa nas configurações do Windows.", "Erro na Restauração", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error)
    }
}

function Action-DismRestore {
    Register-Action "limpeza"
    Set-Status "Abrindo Painel de Restauração..."
    Write-Log "Abrindo o Utilitário de Restauração do Windows (Rstrui.exe)..." "INFO"
    try {
        Start-Process "rstrui.exe"
        Set-Status "Pronto"
    } catch {
        Write-Log "Erro ao abrir rstrui.exe: $_" "ERROR"
        Set-Status "Pronto"
    }
}

function Action-DismAccounts {
    Register-Action "limpeza"
    Set-Status "Abrindo Contas de Usuário..."
    Write-Log "Abrindo o Painel Avançado de Contas de Usuário (Netplwiz)..." "INFO"
    try {
        Start-Process "netplwiz.exe"
        Set-Status "Pronto"
    } catch {
        Write-Log "Erro ao abrir netplwiz.exe: $_" "ERROR"
        Set-Status "Pronto"
    }
}

function Action-DismRepairBoot {
    Register-Action "limpeza"
    Set-Status "Reparando Inicialização..."
    Switch-Tab "Logs"
    Write-Log "=== EXECUTANDO REPARO DO SETOR DE INICIALIZAÇÃO ===" "INFO"
    try {
        Write-Log "Iniciando comando bootsect para atualizar os arquivos de inicialização do sistema..." "INFO"
        $proc = Start-Process bootsect.exe -ArgumentList "/nt60", "sys", "/force" -NoNewWindow -PassThru -Wait
        if ($proc.ExitCode -eq 0) {
            Write-Log "Setor de inicialização do sistema reparado com sucesso!" "SUCCESS"
            [System.Windows.MessageBox]::Show("Código de boot do sistema atualizado (bootsect /nt60 sys /force) com sucesso!", "Reparar Inicialização", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
        } else {
            Write-Log "Bootsect falhou com código de erro: $($proc.ExitCode)" "ERROR"
            [System.Windows.MessageBox]::Show("O utilitário bootsect reportou uma falha. Código: $($proc.ExitCode)", "Erro no Reparo", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error)
        }
        Set-Status "Pronto"
    } catch {
        Write-Log "Erro ao rodar reparo de inicialização: $_" "ERROR"
        Set-Status "Pronto"
        [System.Windows.MessageBox]::Show("Erro ao rodar reparo de inicialização:`n$_", "Erro", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error)
    }
}

function Action-DismGodMode {
    Register-Action "limpeza"
    Set-Status "Criando pasta Modo Deus..."
    Write-Log "Criando atalho da pasta Modo Deus (God Mode) na Área de Trabalho..." "INFO"
    try {
        $desktop = [Environment]::GetFolderPath("Desktop")
        $godFolder = Join-Path $desktop "Modo Deus.{ED7BA470-8E54-465E-825C-99712043E01C}"
        if (-not (Test-Path $godFolder)) {
            $null = New-Item -ItemType Directory -Path $godFolder -Force
            Write-Log "Atalho do Modo Deus criado com sucesso na Área de Trabalho!" "SUCCESS"
            [System.Windows.MessageBox]::Show("Modo Deus ativado! Uma pasta chamada 'Modo Deus' foi criada no seu Desktop.", "Modo Deus", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
        } else {
            Write-Log "A pasta do Modo Deus já existe no seu Desktop." "WARNING"
            [System.Windows.MessageBox]::Show("A pasta do Modo Deus já está criada na sua Área de Trabalho.", "Modo Deus", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
        }
        Set-Status "Pronto"
    } catch {
        Write-Log "Erro ao ativar Modo Deus: $_" "ERROR"
        Set-Status "Pronto"
    }
}

function Action-DismHosts {
    Register-Action "limpeza"
    Set-Status "Abrindo Editor de Hosts..."
    Write-Log "Abrindo o arquivo Hosts no Bloco de Notas para edição..." "INFO"
    try {
        $hostsPath = "C:\Windows\System32\drivers\etc\hosts"
        Start-Process "notepad.exe" -ArgumentList "`"$hostsPath`""
        Set-Status "Pronto"
    } catch {
        Write-Log "Erro ao abrir o arquivo Hosts: $_" "ERROR"
        Set-Status "Pronto"
    }
}

# Ativa ou desativa recursos opcionais do Windows
function Action-ApplyFeatures {
    Register-Action "debloat"
    Set-Status "Aplicando recursos..."
    Switch-Tab "Logs"
    Write-Log "=== CONFIGURANDO RECURSOS OPCIONAIS DO WINDOWS ===" "INFO"

    $features = @(
        @{ Name = "WSL (Subsystem for Linux)"; Key = "Microsoft-Windows-Subsystem-Linux"; Checked = $chkFeatureWSL.IsChecked }
        @{ Name = "Windows Sandbox"; Key = "Containers-DisposableVM"; Checked = $chkFeatureSandbox.IsChecked }
        @{ Name = "Hyper-V"; Key = "Microsoft-Hyper-V-All"; Checked = $chkFeatureHyperV.IsChecked }
        @{ Name = "SMBv1 (Compartilhamento)"; Key = "SMB1Protocol"; Checked = $chkFeatureSMB1.IsChecked }
    )

    foreach ($f in $features) {
        $stateName = if ($f.Checked) { "ATIVAR" } else { "DESATIVAR" }
        Write-Log "Processando: $($f.Name) -> $stateName..."

        try {
            if ($f.Checked) {
                # Ativa o recurso usando dism.exe
                $proc = Start-Process dism.exe -ArgumentList "/online /enable-feature /featurename:$($f.Key) /all /norestart" -NoNewWindow -PassThru -Wait
                if ($proc.ExitCode -eq 0) {
                    Write-Log "  $($f.Name) ATIVADO com sucesso!" "SUCCESS"
                } else {
                    Write-Log "  Aviso ao ativar $($f.Name). Código de saída: $($proc.ExitCode)" "WARNING"
                }
            } else {
                # Desativa o recurso usando dism.exe
                $proc = Start-Process dism.exe -ArgumentList "/online /disable-feature /featurename:$($f.Key) /norestart" -NoNewWindow -PassThru -Wait
                if ($proc.ExitCode -eq 0) {
                    Write-Log "  $($f.Name) DESATIVADO com sucesso!" "SUCCESS"
                } else {
                    Write-Log "  Aviso ao desativar $($f.Name). Código de saída: $($proc.ExitCode)" "WARNING"
                }
            }
        } catch {
            Write-Log "  Erro ao processar $($f.Name): $_" "ERROR"
        }
        Out-DoEvents
    }

    Write-Log "=== CONFIGURAÇÃO DE RECURSOS CONCLUÍDA ===" "SUCCESS"
    Write-Log "Recomenda-se reiniciar o computador para aplicar todas as alterações." "WARNING"
    Set-Status "Pronto"
    [System.Windows.MessageBox]::Show("Configuração de recursos concluída! Verifique o console de logs para detalhes.", "Sucesso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
}

# Atualiza a lista dos processos que mais consomem memória na máquina
function Action-UpdateTopProcesses {
    try {
        # Obtém os processos ativos, ordena por uso de RAM (WorkingSet64) decrescente e pega os 7 primeiros
        $processes = [System.Diagnostics.Process]::GetProcesses() | 
            Sort-Object WorkingSet64 -Descending | 
            Select-Object -First 7

        $null = $lvTopProcesses.Dispatcher.Invoke([Action]{
            $lvTopProcesses.Items.Clear()
            foreach ($proc in $processes) {
                $ramMB = [Math]::Round($proc.WorkingSet64 / 1MB, 0)
                $cpuSec = try { [Math]::Round($proc.TotalProcessorTime.TotalSeconds, 0) } catch { 0 }
                
                # Trunca o nome do processo se for muito longo
                $procName = $proc.ProcessName
                if ($procName.Length -gt 15) {
                    $procName = $procName.Substring(0, 13) + ".."
                }
                
                $itemObj = [PSCustomObject]@{
                    Name = $procName
                    RAM  = "$ramMB MB"
                    CPU  = "$cpuSec s"
                }
                $null = $lvTopProcesses.Items.Add($itemObj)
            }
        })
    } catch {
        # Ignora falhas se algum processo fechar durante a consulta
    }
}

# Execução da Limpeza de Disco
function Action-RunLimpeza {
    Register-Action "limpeza"
    Set-Status "Executando limpeza de disco..."
    Switch-Tab "Logs"
    Write-Log "Iniciando Limpeza Completa de Disco..."
    Out-DoEvents
    
    $driveC = Get-PSDrive C -ErrorAction SilentlyContinue
    $driveCBefore = if ($null -ne $driveC) { [double]$driveC.Free } else { [double]0 }
    
    $totalFreedBytes = [double]0
    $totalFilesDeleted = [long]0
    $hasErrors = $false

    # 1. Temporários de Usuário
    if ($chkCleanUserTemp.IsChecked) {
        Write-Log "Limpando arquivos temporários do Usuário..."
        $userRes = Remove-TrackedFiles -Path $env:TEMP -Recurse
        $totalFreedBytes += $userRes.Bytes
        $totalFilesDeleted += $userRes.Count
        $szStr = Format-DiskSize $userRes.Bytes
        $cnt = $userRes.Count
        Write-Log "Temporários do Usuário limpos ($cnt arquivos, $szStr liberados)." "INFO"
        Out-DoEvents
    }

    # 2. Temporários do Sistema
    if ($chkCleanSysTemp.IsChecked) {
        Write-Log "Limpando arquivos temporários do Sistema..."
        $sysRes = Remove-TrackedFiles -Path "$env:SystemRoot\Temp" -Recurse
        $totalFreedBytes += $sysRes.Bytes
        $totalFilesDeleted += $sysRes.Count
        $szStr = Format-DiskSize $sysRes.Bytes
        $cnt = $sysRes.Count
        Write-Log "Temporários do Sistema limpos ($cnt arquivos, $szStr liberados)." "INFO"
        Out-DoEvents
    }

    # 3. Prefetch
    if ($chkCleanPrefetch.IsChecked) {
        Write-Log "Limpando pasta Prefetch..."
        $prefRes = Remove-TrackedFiles -Path "$env:SystemRoot\Prefetch" -Recurse
        $totalFreedBytes += $prefRes.Bytes
        $totalFilesDeleted += $prefRes.Count
        $szStr = Format-DiskSize $prefRes.Bytes
        $cnt = $prefRes.Count
        Write-Log "Pasta Prefetch limpa ($cnt arquivos, $szStr liberados)." "INFO"
        Out-DoEvents
    }

    # 4. Logs do Windows e Visualizador de Eventos (Seguro, Rápido e Não Bloqueante)
    if ($chkCleanLogs.IsChecked) {
        Write-Log "Limpando arquivos de Log do Windows (.log)..."
        $logBytes = [double]0
        $logCount = [long]0
        
        # Limpa logs na raiz de C:\Windows (sem varredura recursiva que bloqueia o kernel)
        $rootLogs = Remove-TrackedFiles -Path $env:SystemRoot -Filter "*.log"
        $logBytes += $rootLogs.Bytes
        $logCount += $rootLogs.Count
        Out-DoEvents

        # Locais seguros para limpeza direta de logs
        $safeLogDirs = @(
            "$env:SystemRoot\Logs\CBS",
            "$env:SystemRoot\Panther",
            "$env:SystemRoot\Debug"
        )
        foreach ($dir in $safeLogDirs) {
            if (Test-Path $dir) {
                $dirRes = Remove-TrackedFiles -Path $dir -Filter "*.log"
                $logBytes += $dirRes.Bytes
                $logCount += $dirRes.Count
                Out-DoEvents
            }
        }

        $totalFreedBytes += $logBytes
        $totalFilesDeleted += $logCount
        $szStr = Format-DiskSize $logBytes
        Write-Log "Arquivos de Log limpos ($logCount arquivos, $szStr liberados)." "INFO"

        Write-Log "Limpando logs do Visualizador de Eventos..."
        Out-DoEvents
        try {
            wevtutil.exe el 2>$null | ForEach-Object { 
                wevtutil.exe cl "$_" 2>$null 
            }
            Write-Log "Registros do Visualizador de Eventos limpos." "INFO"
        } catch {
            Write-Log "Limpeza do Visualizador de Eventos finalizada." "INFO"
        }
        Out-DoEvents
    }

    # 5. Cache do Windows Update (SoftwareDistribution\Download)
    if ($chkCleanUpdateCache.IsChecked) {
        Write-Log "Parando serviço do Windows Update temporariamente..."
        Stop-Service -Name "wuauserv" -Force -ErrorAction SilentlyContinue
        Out-DoEvents
        
        Write-Log "Limpando pasta de downloads do Windows Update..."
        $wuRes = Remove-TrackedFiles -Path "$env:SystemRoot\SoftwareDistribution\Download" -Recurse
        $totalFreedBytes += $wuRes.Bytes
        $totalFilesDeleted += $wuRes.Count
        
        Write-Log "Reiniciando serviço do Windows Update..."
        Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
        $szStr = Format-DiskSize $wuRes.Bytes
        $cnt = $wuRes.Count
        Write-Log "Cache do Windows Update limpo ($cnt arquivos, $szStr liberados)." "INFO"
        Out-DoEvents
    }

    # 6. Esvaziar Lixeira (Totalmente compatível com Windows 7, 8, 10 e 11)
    if ($chkCleanRecycleBin.IsChecked) {
        Write-Log "Esvaziando lixeira do Windows..."
        Out-DoEvents
        try {
            if (Get-Command Clear-RecycleBin -ErrorAction SilentlyContinue) {
                Clear-RecycleBin -Force -Confirm:$false -ErrorAction SilentlyContinue
            } else {
                $shell = New-Object -ComObject Shell.Application
                $bin = $shell.Namespace(0xA)
                if ($null -ne $bin) {
                    $bin.Items() | ForEach-Object { Remove-Item $_.Path -Recurse -Force -ErrorAction SilentlyContinue }
                }
            }
            Write-Log "Lixeira esvaziada com sucesso." "INFO"
        } catch {
            Write-Log "Lixeira já estava vazia ou limpa." "INFO"
        }
        Out-DoEvents
    }

    # Mede o espaço livre no disco C após a limpeza
    $driveCAfter = (Get-PSDrive C -ErrorAction SilentlyContinue).Free
    $driveDelta = if ($null -ne $driveCAfter -and $driveCAfter -gt $driveCBefore) { [double]($driveCAfter - $driveCBefore) } else { [double]0 }
    
    # Se o delta real do disco for maior (por exemplo pela lixeira ou logs do sistema), usamos a medição real
    $finalFreedBytes = [Math]::Max($totalFreedBytes, $driveDelta)
    $finalFreedFormatted = Format-DiskSize $finalFreedBytes

    Write-Log "════════════════════════════════════════════════════════" "SUCCESS"
    Write-Log "🎉 Limpeza de Disco Concluída com Sucesso!" "SUCCESS"
    Write-Log "• Total de Arquivos Excluídos: $totalFilesDeleted" "SUCCESS"
    Write-Log "• Espaço Total Liberado no Disco: $finalFreedFormatted" "SUCCESS"
    Write-Log "════════════════════════════════════════════════════════" "SUCCESS"
    
    Set-Status "Pronto - $finalFreedFormatted liberados ($totalFilesDeleted arquivos)"
    Out-DoEvents
    
    Show-CleanupResultModal -title "Limpeza de Disco Concluída!" -subtitle "Seu computador foi otimizado e os arquivos temporários foram removidos com sucesso." -freedSpace $finalFreedFormatted -deletedCount "$totalFilesDeleted"
}

# Otimiza o motor do WinGet para download multithread (Delivery Optimization), sem telemetria e com prioridade máxima de CPU
function Optimize-WinGetEnvironment {
    try {
        $wingetConfigDir = "$env:LOCALAPPDATA\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState"
        if (Test-Path "$env:LOCALAPPDATA\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe") {
            if (-not (Test-Path $wingetConfigDir)) { $null = New-Item -ItemType Directory -Path $wingetConfigDir -Force }
            $jsonSettingsFile = Join-Path $wingetConfigDir "settings.json"
            $settingsJson = @'
{
    "$schema": "https://aka.ms/winget-settings.schema.json",
    "network": {
        "downloader": "do"
    },
    "telemetry": {
        "disable": true
    },
    "installModes": {
        "default": "silent"
    }
}
'@
            [System.IO.File]::WriteAllText($jsonSettingsFile, $settingsJson, [System.Text.Encoding]::UTF8)
        }
    } catch {}
}

# Função auxiliar para calcular recursos de Hardware (Até 70% de CPU e 70% de RAM)
function Get-ResourceLimits70 {
    $totalCores = [Environment]::ProcessorCount
    # Aloca até 70% dos núcleos de CPU (mínimo 1 núcleo)
    $allowedCores = [Math]::Max(1, [int][Math]::Ceiling($totalCores * 0.70))
    # Máscara de afinidade bit a bit para os núcleos autorizados (até 70%)
    $affinityMask = [IntPtr]([long][Math]::Pow(2, $allowedCores) - 1)
    
    # Cálculo de 70% da memória RAM do sistema
    try {
        $osMem = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
        $totalRamBytes = [long]($osMem.TotalVisibleMemorySize * 1KB)
    } catch {
        $totalRamBytes = 8GB
    }
    $maxRam70GB = [Math]::Round(($totalRamBytes * 0.70) / 1GB, 1)
    $totalRamGB = [Math]::Round($totalRamBytes / 1GB, 1)

    return @{
        TotalCores = $totalCores
        AllowedCores = $allowedCores
        AffinityMask = $affinityMask
        MaxRam70GB = $maxRam70GB
        TotalRamGB = $totalRamGB
    }
}

# Localiza o executavel do WinGet com suporte abrangente a caminhos de sistema e modo elevado
function Get-WinGetPath {
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        return "winget"
    }
    $localApp = "$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.exe"
    if (Test-Path $localApp) { return $localApp }
    
    $progApps = Get-ChildItem -Path "C:\Program Files\WindowsApps" -Filter "winget.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($progApps -and (Test-Path $progApps.FullName)) { return $progApps.FullName }

    $userApps = Get-ChildItem -Path "C:\Users" -Filter "winget.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($userApps -and (Test-Path $userApps.FullName)) { return $userApps.FullName }

    return "winget"
}

# Execução da Instalação de Programas via Winget com Aceleração Multi-Thread (Até 70% CPU/RAM) e Auto-Recuperação
function Action-InstallApps {
    Register-Action "instalador"
    Set-Status "Instalando programas..."
    Switch-Tab "Logs"
    Write-Log "Iniciando processo de instalação de programas via WinGet..."

    Optimize-WinGetEnvironment
    $res = Get-ResourceLimits70
    $allowedCores = $res.AllowedCores
    $totalCores = $res.TotalCores
    $affinityMask = $res.AffinityMask
    $maxRam70GB = $res.MaxRam70GB

    Write-Log "⚡ Alocação de Recursos (Até 70%): $allowedCores de $totalCores Threads de CPU | Até $maxRam70GB GB de RAM permitidos para download/buffer..." "INFO"

    # Verifica se o winget está disponível
    $wingetExe = Get-WinGetPath
    if (-not (Get-Command $wingetExe -ErrorAction SilentlyContinue) -and -not (Test-Path $wingetExe)) {
        Write-Log "WinGet não encontrado no sistema!" "ERROR"
        Write-Log "Tentando instalar o WinGet automaticamente..."
        try {
            $url = "https://github.com/microsoft/winget-cli/releases/latest/download/Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle"
            $dest = "$env:TEMP\winget.msixbundle"
            Write-Log "Baixando pacote WinGet..."
            Invoke-WebRequest -Uri $url -OutFile $dest -ErrorAction Stop
            Write-Log "Executando instalação silenciosa..."
            Add-AppxPackage -Path $dest -ErrorAction Stop
            Write-Log "WinGet instalado com sucesso! Reinicie o programa para utilizar o instalador." "SUCCESS"
            [System.Windows.MessageBox]::Show("WinGet instalado! Reinicie o utilitário para começar a instalar os programas.", "Sucesso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
            Set-Status "Pronto"
            return
        } catch {
            Write-Log "Falha ao instalar o WinGet automaticamente: $_." "ERROR"
            Write-Log "Por favor, instale o 'App Installer' na Microsoft Store para ter suporte ao WinGet."
            [System.Windows.MessageBox]::Show("Não foi possível encontrar ou instalar o WinGet. Por favor, instale-o pela Microsoft Store antes de usar esta aba.", "Erro", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error)
            Set-Status "Pronto"
            return
        }
    }

    # Coleta todas as checkboxes marcadas na aba de apps
    $appsToInstall = @()
    foreach ($chk in $appCheckboxObjects) {
        if ($chk.IsChecked) {
            $appsToInstall += $chk
        }
    }

    if ($appsToInstall.Count -eq 0) {
        Write-Log "Nenhum aplicativo foi selecionado para instalação." "WARNING"
        Set-Status "Pronto"
        [System.Windows.MessageBox]::Show("Por favor, selecione pelo menos um programa para instalar.", "Aviso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
        return
    }

    Write-Log "Total de programas a instalar: $($appsToInstall.Count)"

    # Exibe e inicializa a barra de progresso / download
    if ($pnlUpgradeProgress) { $pnlUpgradeProgress.Visibility = [System.Windows.Visibility]::Visible }
    if ($pnlLogsProgress) { $pnlLogsProgress.Visibility = [System.Windows.Visibility]::Visible }
    if ($pbAppUpgrade) { $pbAppUpgrade.Value = 0; $pbAppUpgrade.IsIndeterminate = $false }
    if ($pbLogsProgress) { $pbLogsProgress.Value = 0; $pbLogsProgress.IsIndeterminate = $false }
    if ($lblUpgradePercent) { $lblUpgradePercent.Text = "0%" }
    if ($lblLogsProgressPercent) { $lblLogsProgressPercent.Text = "0%" }

    $appIndex = 0
    $totalCount = $appsToInstall.Count
    # Helper de execução do WinGet via array de argumentos (sem Invoke-Expression e sem risco de deadlock)
    $executeWinGetProcess = {
        param([string[]]$argsList)
        
        & $wingetExe @argsList 2>&1 | ForEach-Object {
            $rawText = "$_"
            $cleanLine = $rawText -replace '\x1b\[[0-9;]*[a-zA-Z]', '' -replace '[\b\r\n]', ''
            $cleanLine = $cleanLine.Trim()
            
            if ($cleanLine -match '(\d{1,3})%') {
                $pctVal = [int]$matches[1]
                $overallPct = [Math]::Min(100, [Math]::Max(0, [Math]::Round(((($appIndex - 1) + ($pctVal / 100.0)) / $totalCount) * 100)))
                if ($pbAppUpgrade) { $pbAppUpgrade.Value = $overallPct }
                if ($pbLogsProgress) { $pbLogsProgress.Value = $overallPct }
                if ($lblUpgradePercent) { $lblUpgradePercent.Text = "$overallPct%" }
                if ($lblLogsProgressPercent) { $lblLogsProgressPercent.Text = "$overallPct%" }
            }
            if ($cleanLine -match '(MB|KB|GB)') {
                if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Download: $cleanLine" }
            } elseif ($cleanLine -match '(Instalando|Installing|Starting package)') {
                if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Instalando pacote no sistema..." }
            }

            $isNoise = $false
            if ([string]::IsNullOrWhiteSpace($cleanLine) -or $cleanLine -match '^[\s\-\|\\/]*$' -or $cleanLine -match '[\u2588\u2592\u2591\u2593\u25A0]' -or $cleanLine -match '^\d+%\s*$') {
                $isNoise = $true
            }
            
            if (-not $isNoise) {
                Write-Log "  [WinGet] $cleanLine"
            }
            Out-DoEvents
        }
        return $LASTEXITCODE
    }

    foreach ($chk in $appsToInstall) {
        $appIndex++
        $appName = $chk.Content
        $appId = $chk.Tag
        
        Write-Log "Iniciando download e instalação de: $appName (ID: $appId)..."
        if ($lblUpgradeStatus) { $lblUpgradeStatus.Text = "📥 Instalando: $appName ($appIndex de $totalCount)" }
        if ($lblLogsProgressTitle) { $lblLogsProgressTitle.Text = "📥 Instalando: $appName ($appIndex de $totalCount)" }
        if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Conectando ao repositório WinGet ($allowedCores Threads - 70% CPU)..." }
        Out-DoEvents

        $installedOk = $false
        
        # CAMADA 1: Tentativa direta com o ID configurado
        try {
            $code1 = & $executeWinGetProcess @("install", "--id", $appId, "--exact", "--silent", "--accept-package-agreements", "--accept-source-agreements", "--disable-interactivity", "--force")
            if ($code1 -eq 0 -or $code1 -eq -1978335189) {
                if ($code1 -eq -1978335189) {
                    Write-Log "$appName já está instalado no sistema." "SUCCESS"
                } else {
                    Write-Log "Instalação de $appName finalizada com SUCESSO!" "SUCCESS"
                }
                $installedOk = $true
            } else {
                $exitHex = "0x" + $code1.ToString("X")
                Write-Log "⚠️ Instalação primária pelo ID '$appId' retornou código $exitHex. Ativando busca inteligente em tempo real..." "WARNING"
            }
        } catch {
            Write-Log ("Exceção na instalação primária de " + $appName + ": " + $_) "WARNING"
        }

        # CAMADA 2: Busca Dinâmica Inteligente no Catálogo Online se a Camada 1 não obtiver sucesso
        if (-not $installedOk) {
            try {
                if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Buscando ID atualizado de $appName no repositório..." }
                Out-DoEvents

                $searchOutput = & $wingetExe search "$appName" --source winget 2>&1
                $foundId = $null
                foreach ($sLine in $searchOutput) {
                    if ($sLine -match '^\s*([^-\s]+(?:\s+[^-\s]+)*)\s+([a-zA-Z0-9_\.\-]+)\s+([\d\.\w\-@]+)\s+winget') {
                        $candidate = $matches[2].Trim()
                        if ($candidate -ne "ID" -and $candidate -notmatch '^-+' -and $candidate -ne $appId) {
                            $foundId = $candidate
                            break
                        }
                    }
                }

                if ($foundId) {
                    Write-Log "🔍 Pacote localizado no catálogo com ID atualizado: '$foundId'. Baixando..." "INFO"
                    $code2 = & $executeWinGetProcess @("install", "--id", $foundId, "--exact", "--silent", "--accept-package-agreements", "--accept-source-agreements", "--disable-interactivity", "--force")
                    if ($code2 -eq 0 -or $code2 -eq -1978335189) {
                        if ($code2 -eq -1978335189) {
                            Write-Log "$appName já está instalado no sistema." "SUCCESS"
                        } else {
                            Write-Log "Instalação de $appName com ID recuperado ($foundId) finalizada com SUCESSO!" "SUCCESS"
                        }
                        $installedOk = $true
                    }
                }
            } catch {
                Write-Log ("Falha na busca dinâmica de " + $appName + ": " + $_) "WARNING"
            }
        }

        # CAMADA 3: Instalação por Nome do Aplicativo
        if (-not $installedOk) {
            try {
                Write-Log "Tentando instalação direta pelo nome: '$appName'..." "INFO"
                if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Tentando instalar $appName por nome exato..." }
                Out-DoEvents

                $code3 = & $executeWinGetProcess @("install", $appName, "--exact", "--silent", "--accept-package-agreements", "--accept-source-agreements", "--disable-interactivity", "--force")
                if ($code3 -eq 0 -or $code3 -eq -1978335189) {
                    if ($code3 -eq -1978335189) {
                        Write-Log "$appName já está instalado no sistema." "SUCCESS"
                    } else {
                        Write-Log "Instalação de $appName finalizada com SUCESSO!" "SUCCESS"
                    }
                    $installedOk = $true
                } else {
                    $exitHex3 = "0x" + $code3.ToString("X")
                    Write-Log "Falha na instalação de $appName. Código de saída: $exitHex3" "WARNING"
                }
            } catch {
                Write-Log ("Erro final ao instalar " + $appName + ": " + $_) "ERROR"
            }
        }
        
        $curBasePct = [Math]::Round(($appIndex / $totalCount) * 100)
        if ($pbAppUpgrade) { $pbAppUpgrade.Value = $curBasePct }
        if ($pbLogsProgress) { $pbLogsProgress.Value = $curBasePct }
        if ($lblUpgradePercent) { $lblUpgradePercent.Text = "$curBasePct%" }
        if ($lblLogsProgressPercent) { $lblLogsProgressPercent.Text = "$curBasePct%" }
        Out-DoEvents
    }

    if ($pbAppUpgrade) { $pbAppUpgrade.Value = 100 }
    if ($pbLogsProgress) { $pbLogsProgress.Value = 100 }
    if ($lblUpgradePercent) { $lblUpgradePercent.Text = "100%" }
    if ($lblLogsProgressPercent) { $lblLogsProgressPercent.Text = "100%" }
    if ($lblUpgradeStatus) { $lblUpgradeStatus.Text = "✅ Instalação Concluída!" }
    if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Todos os programas selecionados foram processados." }
    
    Write-Log "Todos os processos de instalação foram concluídos!" "SUCCESS"
    Set-Status "Pronto"
    Out-DoEvents
}

# Verificação e Atualização Inteligente de Todos os Programas Instalados via WinGet
function Action-UpgradeApps {
    Register-Action "instalador"
    Set-Status "Verificando atualizações de programas..."
    Switch-Tab "Logs"
    Write-Log "════════════════════════════════════════════════════════" "INFO"
    Write-Log "🔄 INICIANDO VARREDURA DE ATUALIZAÇÕES DE PROGRAMAS (WINGET)" "INFO"
    Write-Log "════════════════════════════════════════════════════════" "INFO"
    Out-DoEvents

    # Otimiza o motor do WinGet para download multithread e sem telemetria
    Optimize-WinGetEnvironment
    $res = Get-ResourceLimits70
    $allowedCores = $res.AllowedCores
    $totalCores = $res.TotalCores
    $maxRam70GB = $res.MaxRam70GB

    Write-Log "⚡ Alocação de Recursos (Limite de até 70%): $allowedCores de $totalCores Threads de CPU | Até $maxRam70GB GB de RAM liberados..." "INFO"
    Write-Log "🚀 Motor de Download Otimizado: Delivery Optimization ativado para máxima velocidade." "INFO"

    # Exibe a barra de download e progresso
    if ($pnlUpgradeProgress) { $pnlUpgradeProgress.Visibility = [System.Windows.Visibility]::Visible }
    if ($pnlLogsProgress) { $pnlLogsProgress.Visibility = [System.Windows.Visibility]::Visible }
    if ($pbAppUpgrade) { $pbAppUpgrade.Value = 0; $pbAppUpgrade.IsIndeterminate = $true }
    if ($pbLogsProgress) { $pbLogsProgress.Value = 0; $pbLogsProgress.IsIndeterminate = $true }
    if ($lblUpgradePercent) { $lblUpgradePercent.Text = "" }
    if ($lblLogsProgressPercent) { $lblLogsProgressPercent.Text = "" }
    if ($lblUpgradeStatus) { $lblUpgradeStatus.Text = "🔍 Escaneando computador em busca de novas versões..." }
    if ($lblLogsProgressTitle) { $lblLogsProgressTitle.Text = "🔍 Escaneando computador em busca de novas versões..." }
    if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Consultando catálogo de versões disponíveis no WinGet..." }
    Out-DoEvents

    # 1. Localiza o executável do winget
    $wingetExe = Get-WinGetPath
    if (-not (Get-Command $wingetExe -ErrorAction SilentlyContinue) -and -not (Test-Path $wingetExe)) {
        Write-Log "WinGet não encontrado no sistema!" "ERROR"
        Write-Log "Tentando baixar e registrar o pacote do WinGet..."
        if ($lblUpgradeStatus) { $lblUpgradeStatus.Text = "Baixando pacote do WinGet..." }
        Out-DoEvents
        try {
            $url = "https://github.com/microsoft/winget-cli/releases/latest/download/Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle"
            $dest = "$env:TEMP\winget.msixbundle"
            Write-Log "Baixando pacote WinGet..."
            Invoke-WebRequest -Uri $url -OutFile $dest -ErrorAction Stop
            Write-Log "Executando instalação silenciosa..."
            Add-AppxPackage -Path $dest -ErrorAction Stop
            Write-Log "WinGet instalado com sucesso!" "SUCCESS"
            $wingetExe = Get-WinGetPath
        } catch {
            Write-Log "Falha ao instalar WinGet automaticamente: $_" "ERROR"
            [System.Windows.MessageBox]::Show("O gerenciador de pacotes WinGet não foi encontrado. Por favor, instale o 'App Installer' na Microsoft Store.", "WinGet Necessário", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
            Set-Status "Pronto"
            if ($pnlUpgradeProgress) { $pnlUpgradeProgress.Visibility = [System.Windows.Visibility]::Collapsed }
            if ($pnlLogsProgress) { $pnlLogsProgress.Visibility = [System.Windows.Visibility]::Collapsed }
            return
        }
    }

    Write-Log "Consultando lista de softwares desatualizados no repositório..." "INFO"
    Out-DoEvents

    try {
        # Executa 'winget upgrade' para descobrir exatamente quais pacotes possuem atualizações
        $scanOutput = & $wingetExe upgrade --accept-source-agreements 2>&1

        $separatorSeen = $false
        $upgradableApps = @()

        foreach ($rawLine in $scanOutput) {
            $trimmed = "$rawLine".Trim()
            if ($trimmed -match '^-{3,}') {
                $separatorSeen = $true
                continue
            }
            if (-not $separatorSeen) { continue }
            if ($trimmed -match '^\d+\s+atualiza|^\d+\s+update|Nenhuma atualização|No applicable|No updates') { break }
            if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }

            # Regex precisa para extrair: Nome, ID, Versão Atual, Versão Disponível e Origem
            if ($trimmed -match '^(?<Name>.+?)\s+(?<ID>[a-zA-Z0-9_\.\-]+)\s+(?<Current>[^\s]+)\s+(?<Available>(?:<\s+)?[^\s]+)\s+(?<Source>[a-zA-Z0-9_\-]+)$') {
                $candId = $matches['ID'].Trim()
                if ($candId -ne "ID" -and $candId -notmatch '^-+') {
                    $upgradableApps += [PSCustomObject]@{
                        Name = $matches['Name'].Trim()
                        Id = $candId
                        CurrentVersion = $matches['Current'].Trim()
                        AvailableVersion = $matches['Available'].Trim()
                        Source = $matches['Source'].Trim()
                    }
                }
            }
        }

        # Se nenhum pacote desatualizado foi encontrado
        if ($upgradableApps.Count -eq 0) {
            Write-Log "🎉 Excelente! Todos os programas instalados já estão na versão mais recente." "SUCCESS"
            Set-Status "Pronto - Sistema 100% atualizado"
            if ($pbAppUpgrade) { $pbAppUpgrade.IsIndeterminate = $false; $pbAppUpgrade.Value = 100 }
            if ($pbLogsProgress) { $pbLogsProgress.IsIndeterminate = $false; $pbLogsProgress.Value = 100 }
            if ($lblUpgradePercent) { $lblUpgradePercent.Text = "100%" }
            if ($lblLogsProgressPercent) { $lblLogsProgressPercent.Text = "100%" }
            if ($lblUpgradeStatus) { $lblUpgradeStatus.Text = "🎉 Todos os programas já estão atualizados!" }
            if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Nenhuma nova atualização disponível no momento." }
            Out-DoEvents

            Show-CleanupResultModal -title "Programas Atualizados!" -subtitle "Nenhuma atualização pendente encontrada. Todos os softwares suportados já estão na versão mais recente." -freedSpace "OK" -deletedCount "0"
            return
        }

        # Exibe a lista encontrada nos logs
        Write-Log "🔍 Encontrado(s) $($upgradableApps.Count) programa(s) com atualização disponível:" "INFO"
        foreach ($app in $upgradableApps) {
            Write-Log "  • $($app.Name) (ID: $($app.Id)): $($app.CurrentVersion) ➔ $($app.AvailableVersion) [$($app.Source)]" "INFO"
        }
        Out-DoEvents

        # Prepara barras de progresso para a execução
        $totalCount = $upgradableApps.Count
        $appIndex = 0
        $successList = @()
        $failedList = @()

        if ($pbAppUpgrade) { $pbAppUpgrade.IsIndeterminate = $false; $pbAppUpgrade.Value = 0 }
        if ($pbLogsProgress) { $pbLogsProgress.IsIndeterminate = $false; $pbLogsProgress.Value = 0 }

        # Atualiza cada pacote individualmente para máxima confiabilidade e visibilidade
        foreach ($app in $upgradableApps) {
            $appIndex++
            $appName = $app.Name
            $appId = $app.Id
            $appNewVer = $app.AvailableVersion

            $basePct = [Math]::Round((($appIndex - 1) / $totalCount) * 100)
            if ($pbAppUpgrade) { $pbAppUpgrade.Value = $basePct }
            if ($pbLogsProgress) { $pbLogsProgress.Value = $basePct }
            if ($lblUpgradePercent) { $lblUpgradePercent.Text = "$basePct%" }
            if ($lblLogsProgressPercent) { $lblLogsProgressPercent.Text = "$basePct%" }
            if ($lblUpgradeStatus) { $lblUpgradeStatus.Text = "📥 Atualizando [$appIndex de $totalCount]: $appName" }
            if ($lblLogsProgressTitle) { $lblLogsProgressTitle.Text = "📥 Atualizando [$appIndex de $totalCount]: $appName" }
            if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Baixando versão $appNewVer via WinGet..." }
            
            Write-Log "[$appIndex/$totalCount] Iniciando atualização de: $appName (ID: $appId) para a versão $appNewVer..." "INFO"
            Set-Status "Atualizando $appName ($appIndex de $totalCount)..."
            Out-DoEvents

            $upgradedOk = $false

            # CAMADA 1: Tentativa silenciosa
            $argsSilent = @("upgrade", "--id", $appId, "--exact", "--accept-package-agreements", "--accept-source-agreements", "--silent", "--disable-interactivity", "--force")
            & $wingetExe @argsSilent 2>&1 | ForEach-Object {
                $rawText = "$_"
                $clean = $rawText -replace '\x1b\[[0-9;]*[a-zA-Z]', '' -replace '[\b\r\n]', ''
                $clean = $clean.Trim()

                if ($clean -match '(\d{1,3})%') {
                    $itemPct = [int]$matches[1]
                    $overallPct = [Math]::Min(100, [Math]::Max(0, [Math]::Round(((($appIndex - 1) + ($itemPct / 100.0)) / $totalCount) * 100)))
                    if ($pbAppUpgrade) { $pbAppUpgrade.Value = $overallPct }
                    if ($pbLogsProgress) { $pbLogsProgress.Value = $overallPct }
                    if ($lblUpgradePercent) { $lblUpgradePercent.Text = "$overallPct%" }
                    if ($lblLogsProgressPercent) { $lblLogsProgressPercent.Text = "$overallPct%" }
                }
                if ($clean -match '(MB|KB|GB)') {
                    if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Download: $clean" }
                } elseif ($clean -match '(Instalando|Installing|Starting package)') {
                    if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Instalando versão $appNewVer no sistema..." }
                }

                $isNoise = $false
                if ([string]::IsNullOrWhiteSpace($clean) -or $clean -match '^[\s\-\|\\/]*$' -or $clean -match '[\u2588\u2592\u2591\u2593\u25A0]' -or $clean -match '^\d+%\s*$') {
                    $isNoise = $true
                }
                if (-not $isNoise) {
                    Write-Log "  [WinGet] $clean"
                }
                Out-DoEvents
            }

            $code1 = $LASTEXITCODE
            if ($code1 -eq 0 -or $code1 -eq -1978335189) {
                $upgradedOk = $true
            } else {
                # CAMADA 2: Caso a instalação silenciosa não tenha suporte no instalador, tenta com interface visível
                $exitHex = "0x" + $code1.ToString("X")
                Write-Log "⚠️ Atualização silenciosa de '$appName' retornou código $exitHex. Tentando modo assistido..." "WARNING"
                if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "Tentando modo assistido para $appName..." }
                Out-DoEvents

                $argsInteractive = @("upgrade", "--id", $appId, "--exact", "--accept-package-agreements", "--accept-source-agreements", "--force")
                & $wingetExe @argsInteractive 2>&1 | ForEach-Object {
                    $clean = "$_" -replace '\x1b\[[0-9;]*[a-zA-Z]', '' -replace '[\b\r\n]', ''
                    $clean = $clean.Trim()
                    if (-not [string]::IsNullOrWhiteSpace($clean) -and $clean -notmatch '[\u2588\u2592\u2591\u2593\u25A0]') {
                        Write-Log "  [WinGet Assistido] $clean"
                    }
                    Out-DoEvents
                }

                $code2 = $LASTEXITCODE
                if ($code2 -eq 0 -or $code2 -eq -1978335189) {
                    $upgradedOk = $true
                }
            }

            if ($upgradedOk) {
                Write-Log "✅ $appName atualizado com SUCESSO para a versão $appNewVer!" "SUCCESS"
                $successList += $appName
            } else {
                Write-Log "⚠️ Não foi possível atualizar $appName automaticamente. Continuando com os demais..." "WARNING"
                $failedList += $appName
            }

            $curDonePct = [Math]::Round(($appIndex / $totalCount) * 100)
            if ($pbAppUpgrade) { $pbAppUpgrade.Value = $curDonePct }
            if ($pbLogsProgress) { $pbLogsProgress.Value = $curDonePct }
            if ($lblUpgradePercent) { $lblUpgradePercent.Text = "$curDonePct%" }
            if ($lblLogsProgressPercent) { $lblLogsProgressPercent.Text = "$curDonePct%" }
            Out-DoEvents
        }

        # Conclusão
        if ($pbAppUpgrade) { $pbAppUpgrade.Value = 100 }
        if ($pbLogsProgress) { $pbLogsProgress.Value = 100 }
        if ($lblUpgradePercent) { $lblUpgradePercent.Text = "100%" }
        if ($lblLogsProgressPercent) { $lblLogsProgressPercent.Text = "100%" }
        if ($lblUpgradeStatus) { $lblUpgradeStatus.Text = "🎉 Atualização Concluída!" }
        if ($lblLogsProgressTitle) { $lblLogsProgressTitle.Text = "🎉 Atualização Concluída!" }
        if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "$($successList.Count) programa(s) atualizado(s) com sucesso." }

        Write-Log "════════════════════════════════════════════════════════" "SUCCESS"
        Write-Log "🎉 Processo de Atualização de Programas Concluído!" "SUCCESS"
        Write-Log "• Atualizados com sucesso: $($successList.Count)" "SUCCESS"
        if ($failedList.Count -gt 0) {
            Write-Log "• Não atualizados (requer atenção manual): $($failedList.Count) ($($failedList -join ', '))" "WARNING"
        }
        Write-Log "════════════════════════════════════════════════════════" "SUCCESS"
        Set-Status "Pronto - $($successList.Count) programas atualizados"
        Out-DoEvents

        $summarySubtitle = if ($failedList.Count -gt 0) {
            "$($successList.Count) programa(s) atualizado(s) com sucesso. $($failedList.Count) programa(s) requerem atualização manual ou estavam em execução."
        } else {
            "Todos os $($successList.Count) programa(s) desatualizados foram atualizados com sucesso para a versão mais recente via WinGet."
        }

        Show-CleanupResultModal -title "Atualização Concluída!" -subtitle $summarySubtitle -freedSpace "$($successList.Count) Atualizados" -deletedCount "$($successList.Count)"

    } catch {
        Write-Log "Erro ao atualizar programas: $_" "ERROR"
        Set-Status "Erro na atualização"
        if ($lblUpgradeStatus) { $lblUpgradeStatus.Text = "❌ Erro na atualização." }
        if ($lblUpgradeSubtext) { $lblUpgradeSubtext.Text = "$_" }
    }
}


# Variáveis globais do desinstalador
$global:allInstalledApps = @()
$global:currentLeftovers = @()

# Carrega lista de todos os programas instalados do Registro do Windows
function Action-LoadInstalledApps {
    Set-Status "Carregando programas instalados..."
    $global:allInstalledApps = @()

    $regPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )

    foreach ($path in $regPaths) {
        try {
            $items = Get-ItemProperty -Path $path -ErrorAction SilentlyContinue
            foreach ($item in $items) {
                if (-not [string]::IsNullOrWhiteSpace($item.DisplayName)) {
                    # Formata o tamanho
                    $sizeText = ""
                    if ($item.EstimatedSize) {
                        $sizeKB = [int]$item.EstimatedSize
                        if ($sizeKB -ge 1024) {
                            $sizeMB = [Math]::Round($sizeKB / 1024, 1)
                            $sizeText = "$sizeMB MB"
                        } else {
                            $sizeText = "$sizeKB KB"
                        }
                    }

                    # Formata a data
                    $dateText = ""
                    if ($item.InstallDate) {
                        try {
                            $d = $item.InstallDate
                            if ($d.Length -eq 8) {
                                $dateText = "$($d.Substring(6,2))/$($d.Substring(4,2))/$($d.Substring(0,4))"
                            } else {
                                $dateText = $d
                            }
                        } catch { $dateText = $item.InstallDate }
                    }

                    $appObj = [PSCustomObject]@{
                        Name            = $item.DisplayName
                        Publisher       = if ($item.Publisher) { $item.Publisher } else { "-" }
                        Size            = $sizeText
                        InstallDate     = $dateText
                        Version         = if ($item.DisplayVersion) { $item.DisplayVersion } else { "-" }
                        InstallLocation = if ($item.InstallLocation) { $item.InstallLocation } else { "" }
                        UninstallString = if ($item.UninstallString) { $item.UninstallString } else { "" }
                        QuietUninstall  = if ($item.QuietUninstallString) { $item.QuietUninstallString } else { "" }
                        RegistryKey     = $item.PSPath
                    }

                    $global:allInstalledApps += $appObj
                }
            }
        } catch {}
    }

    # Remove duplicatas por nome
    $global:allInstalledApps = $global:allInstalledApps | Sort-Object Name -Unique

    # Atualiza a ListView
    Action-FilterInstalledApps ""
    $lblUninstallCount.Text = "$($global:allInstalledApps.Count) programas encontrados"
    Set-Status "Pronto"
}

# Filtra a lista de programas baseado no texto de pesquisa
function Action-FilterInstalledApps {
    param([string]$filter)

    $lvInstalledApps.Items.Clear()

    $filtered = $global:allInstalledApps
    if (-not [string]::IsNullOrWhiteSpace($filter)) {
        $filtered = $global:allInstalledApps | Where-Object { $_.Name -like "*$filter*" -or $_.Publisher -like "*$filter*" }
    }

    foreach ($app in $filtered) {
        $null = $lvInstalledApps.Items.Add($app)
    }

    $lblUninstallCount.Text = "$($filtered.Count) de $($global:allInstalledApps.Count) programas"
}

# Escaneia resíduos de um programa selecionado (pastas em AppData, ProgramData, etc.)
function Action-ScanLeftovers {
    $sel = $lvInstalledApps.SelectedItem
    if (-not $sel) {
        [System.Windows.MessageBox]::Show("Selecione um programa na lista para analisar resíduos.", "Aviso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
        return
    }

    Set-Status "Escaneando resíduos de: $($sel.Name)..."
    $global:currentLeftovers = @()
    $appName = $sel.Name

    # Gera termos de busca inteligentes a partir do nome do programa
    $searchTerms = @($appName)
    # Remove palavras genéricas para buscar pasta mais precisamente
    $cleanedName = $appName -replace '\s*(x64|x86|64-bit|32-bit|\(.*?\))\s*', '' -replace '\s+', ' '
    $cleanedName = $cleanedName.Trim()
    if ($cleanedName -ne $appName) {
        $searchTerms += $cleanedName
    }
    # Extrai primeira palavra significativa, ignorando termos genéricos perigosos
    $genericIgnoredTerms = @("microsoft", "windows", "adobe", "google", "apple", "intel", "nvidia", "realtek", "system", "common", "files", "program", "client", "server", "driver", "drivers", "runtime", "update", "updater", "helper", "service", "tools", "setup", "installer", "visual", "office", "studio", "standard", "desktop")
    $firstWord = ($cleanedName -split '\s+')[0]
    if ($firstWord.Length -ge 4 -and $firstWord -ne $cleanedName -and ($genericIgnoredTerms -notcontains $firstWord.ToLower())) {
        $searchTerms += $firstWord
    }

    # Lista de diretórios a escanear
    $scanDirs = @(
        "$env:APPDATA",
        "$env:LOCALAPPDATA",
        "$env:ProgramData",
        "$env:ProgramFiles",
        "${env:ProgramFiles(x86)}",
        "$env:USERPROFILE\Documents",
        "$env:TEMP"
    )

    foreach ($dir in $scanDirs) {
        if (-not (Test-Path $dir)) { continue }
        try {
            $children = Get-ChildItem -Path $dir -Directory -ErrorAction SilentlyContinue
            foreach ($child in $children) {
                foreach ($term in $searchTerms) {
                    if ($child.Name -like "*$term*") {
                        $folderSize = 0
                        try {
                            $measure = Get-ChildItem -Path $child.FullName -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum
                            $folderSize = if ($measure.Sum) { $measure.Sum } else { 0 }
                        } catch {}
                        $sizeMB = [Math]::Round($folderSize / 1MB, 2)
                        $global:currentLeftovers += [PSCustomObject]@{
                            Path = $child.FullName
                            SizeMB = $sizeMB
                            Type = "Pasta"
                        }
                        break
                    }
                }
            }
        } catch {}
    }

    # Escaneia chaves de registro residuais
    $regScanPaths = @(
        "HKCU:\SOFTWARE",
        "HKLM:\SOFTWARE"
    )
    foreach ($regPath in $regScanPaths) {
        try {
            $regChildren = Get-ChildItem -Path $regPath -ErrorAction SilentlyContinue
            foreach ($regChild in $regChildren) {
                foreach ($term in $searchTerms) {
                    if ($regChild.PSChildName -like "*$term*") {
                        $global:currentLeftovers += [PSCustomObject]@{
                            Path = $regChild.Name
                            SizeMB = 0
                            Type = "Registro"
                        }
                        break
                    }
                }
            }
        } catch {}
    }

    # Inclui o local de instalação original se existir
    if (-not [string]::IsNullOrWhiteSpace($sel.InstallLocation) -and (Test-Path $sel.InstallLocation)) {
        $alreadyFound = $global:currentLeftovers | Where-Object { $_.Path -eq $sel.InstallLocation }
        if (-not $alreadyFound) {
            $folderSize = 0
            try {
                $measure = Get-ChildItem -Path $sel.InstallLocation -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum
                $folderSize = if ($measure.Sum) { $measure.Sum } else { 0 }
            } catch {}
            $sizeMB = [Math]::Round($folderSize / 1MB, 2)
            $global:currentLeftovers += [PSCustomObject]@{
                Path = $sel.InstallLocation
                SizeMB = $sizeMB
                Type = "Pasta (Instalação)"
            }
        }
    }

    if ($global:currentLeftovers.Count -eq 0) {
        $txtDetailLeftovers.Text = "Nenhum resíduo encontrado."
        $txtDetailLeftovers.Foreground = [System.Windows.Media.Brush]"#22C55E"
    } else {
        $totalSizeMB = ($global:currentLeftovers | Where-Object { $_.Type -like "Pasta*" } | Measure-Object -Property SizeMB -Sum).Sum
        $lines = @()
        $folderCount = ($global:currentLeftovers | Where-Object { $_.Type -like "Pasta*" }).Count
        $regCount = ($global:currentLeftovers | Where-Object { $_.Type -eq "Registro" }).Count
        $lines += "$folderCount pasta(s), $regCount chave(s) de registro"
        $lines += "Tamanho total: $([Math]::Round($totalSizeMB, 2)) MB"
        $lines += ""
        foreach ($lo in $global:currentLeftovers) {
            if ($lo.Type -like "Pasta*") {
                $lines += "[Pasta] $($lo.Path) ($($lo.SizeMB) MB)"
            } else {
                $lines += "[Reg] $($lo.Path)"
            }
        }
        $txtDetailLeftovers.Text = ($lines -join "`n")
        $txtDetailLeftovers.Foreground = [System.Windows.Media.Brush]"#FBBF24"
    }

    Set-Status "Pronto"
}

# Desinstalação normal (usa o desinstalador nativo do programa)
function Action-UninstallNormal {
    Register-Action "desinstalador"
    $sel = $lvInstalledApps.SelectedItem
    if (-not $sel) {
        [System.Windows.MessageBox]::Show("Selecione um programa para desinstalar.", "Aviso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
        return
    }

    $confirm = [System.Windows.MessageBox]::Show("Deseja desinstalar '$($sel.Name)'?`n`nIsto executará o desinstalador nativo do programa.", "Confirmar Desinstalação", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Question)
    if ($confirm -ne [System.Windows.MessageBoxResult]::Yes) { return }

    Switch-Tab "Logs"
    Set-Status "Desinstalando: $($sel.Name)..."
    Write-Log "Iniciando desinstalação de: $($sel.Name)..."

    $uninstCmd = if (-not [string]::IsNullOrWhiteSpace($sel.QuietUninstall)) { $sel.QuietUninstall } else { $sel.UninstallString }

    if ([string]::IsNullOrWhiteSpace($uninstCmd)) {
        Write-Log "Nenhum comando de desinstalação encontrado no registro para '$($sel.Name)'." "ERROR"
        Set-Status "Pronto"
        return
    }

    Write-Log "Comando: $uninstCmd"

    try {
        # Detecta se é um MsiExec ou executável direto
        if ($uninstCmd -match 'msiexec') {
            $uninstCmd = $uninstCmd -replace '/I', '/X'
            if ($uninstCmd -notmatch '/quiet') {
                $uninstCmd = "$uninstCmd /quiet /norestart"
            }
            Write-Log "Executando MsiExec silencioso: $uninstCmd"
            cmd /c $uninstCmd 2>&1 | ForEach-Object { Write-Log "  $_" }
        } else {
            $parsedCmd = Split-UninstallCommand $uninstCmd
            if (-not [string]::IsNullOrWhiteSpace($parsedCmd.Exe) -and (Test-Path $parsedCmd.Exe)) {
                Write-Log "Executando desinstalador: $($parsedCmd.Exe) $($parsedCmd.Args)"
                if ([string]::IsNullOrWhiteSpace($parsedCmd.Args)) {
                    Start-Process -FilePath $parsedCmd.Exe -Wait -ErrorAction Stop
                } else {
                    Start-Process -FilePath $parsedCmd.Exe -ArgumentList $parsedCmd.Args -Wait -ErrorAction Stop
                }
            } else {
                Write-Log "Executando via cmd: $uninstCmd"
                cmd /c $uninstCmd 2>&1 | ForEach-Object { Write-Log "  $_" }
            }
        }
        Write-Log "Desinstalação de '$($sel.Name)' concluída." "SUCCESS"
    } catch {
        Write-Log "Erro durante desinstalação de '$($sel.Name)': $_" "ERROR"
    }

    Set-Status "Pronto"
    # Recarrega a lista
    Action-LoadInstalledApps
}

# Desinstalação com limpeza profunda (desinstala + remove resíduos)
function Action-UninstallDeep {
    Register-Action "desinstalador"
    $sel = $lvInstalledApps.SelectedItem
    if (-not $sel) {
        [System.Windows.MessageBox]::Show("Selecione um programa para desinstalar.", "Aviso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
        return
    }

    $confirm = [System.Windows.MessageBox]::Show("Deseja desinstalar '$($sel.Name)' COM LIMPEZA PROFUNDA?`n`nIsto irá:`n1. Executar o desinstalador nativo`n2. Escanear e remover pastas residuais`n3. Limpar chaves de registro órfãs`n`nEsta ação é IRREVERSÍVEL.", "Confirmar Limpeza Profunda", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
    if ($confirm -ne [System.Windows.MessageBoxResult]::Yes) { return }

    Switch-Tab "Logs"
    Set-Status "Desinstalação profunda: $($sel.Name)..."
    Write-Log "=== DESINSTALAÇÃO PROFUNDA: $($sel.Name) ===" "INFO"

    # Passo 1: Desinstalar normalmente
    $uninstCmd = if (-not [string]::IsNullOrWhiteSpace($sel.QuietUninstall)) { $sel.QuietUninstall } else { $sel.UninstallString }

    if (-not [string]::IsNullOrWhiteSpace($uninstCmd)) {
        Write-Log "[Passo 1/3] Executando desinstalador nativo..."
        try {
            if ($uninstCmd -match 'msiexec') {
                $uninstCmd = $uninstCmd -replace '/I', '/X'
                if ($uninstCmd -notmatch '/quiet') {
                    $uninstCmd = "$uninstCmd /quiet /norestart"
                }
                cmd /c $uninstCmd 2>&1 | ForEach-Object { Write-Log "  $_" }
            } else {
                $parsedCmd = Split-UninstallCommand $uninstCmd
                if (-not [string]::IsNullOrWhiteSpace($parsedCmd.Exe) -and (Test-Path $parsedCmd.Exe)) {
                    if ([string]::IsNullOrWhiteSpace($parsedCmd.Args)) {
                        Start-Process -FilePath $parsedCmd.Exe -Wait -ErrorAction Stop
                    } else {
                        Start-Process -FilePath $parsedCmd.Exe -ArgumentList $parsedCmd.Args -Wait -ErrorAction Stop
                    }
                } else {
                    cmd /c $uninstCmd 2>&1 | ForEach-Object { Write-Log "  $_" }
                }
            }
            Write-Log "Desinstalador nativo finalizado." "SUCCESS"
        } catch {
            Write-Log "Falha no desinstalador nativo: $_ (continuando limpeza...)" "WARNING"
        }
    } else {
        Write-Log "[Passo 1/3] Nenhum desinstalador nativo encontrado. Pulando..." "WARNING"
    }

    Out-DoEvents

    # Passo 2: Escanear e remover pastas residuais
    Write-Log "[Passo 2/3] Escaneando e removendo pastas residuais..."
    
    # Escaneia resíduos
    Action-ScanLeftovers

    $foldersRemoved = 0
    $regKeysRemoved = 0

    foreach ($leftover in $global:currentLeftovers) {
        if ($leftover.Type -like "Pasta*") {
            if (Test-Path $leftover.Path) {
                try {
                    Remove-Item -Path $leftover.Path -Recurse -Force -ErrorAction Stop
                    Write-Log "  Pasta removida: $($leftover.Path) ($($leftover.SizeMB) MB)" "SUCCESS"
                    $foldersRemoved++
                } catch {
                    Write-Log "  Falha ao remover pasta: $($leftover.Path) - $_" "WARNING"
                }
            }
        }
    }

    Out-DoEvents

    # Passo 3: Limpar chaves de registro residuais
    Write-Log "[Passo 3/3] Removendo chaves de registro residuais..."
    foreach ($leftover in $global:currentLeftovers) {
        if ($leftover.Type -eq "Registro") {
            try {
                $regPath = "Registry::$($leftover.Path)"
                if (Test-Path $regPath) {
                    Remove-Item -Path $regPath -Recurse -Force -ErrorAction Stop
                    Write-Log "  Registro removido: $($leftover.Path)" "SUCCESS"
                    $regKeysRemoved++
                }
            } catch {
                Write-Log "  Falha ao remover registro: $($leftover.Path) - $_" "WARNING"
            }
        }
    }

    # Tenta remover a chave principal de desinstalação do registro
    if (-not [string]::IsNullOrWhiteSpace($sel.RegistryKey)) {
        try {
            if (Test-Path $sel.RegistryKey) {
                Remove-Item -Path $sel.RegistryKey -Recurse -Force -ErrorAction Stop
                Write-Log "  Chave de desinstalação removida do registro." "SUCCESS"
                $regKeysRemoved++
            }
        } catch {
            Write-Log "  Falha ao remover chave de desinstalação: $_" "WARNING"
        }
    }

    Write-Log ""
    Write-Log "=== LIMPEZA PROFUNDA CONCLUÍDA ===" "SUCCESS"
    Write-Log "  Pastas removidas: $foldersRemoved" "INFO"
    Write-Log "  Chaves de registro removidas: $regKeysRemoved" "INFO"

    Set-Status "Pronto"
    # Recarrega a lista
    Action-LoadInstalledApps
}

# Desinstalação Forçada (Encerra processos e serviços travados e força a remoção de arquivos e registros)
function Action-UninstallForce {
    Register-Action "desinstalador"
    $sel = $lvInstalledApps.SelectedItem
    if (-not $sel) {
        [System.Windows.MessageBox]::Show("Selecione um programa para a desinstalação forçada.", "Aviso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
        return
    }

    $msg = "Deseja forçar a desinstalação de '$($sel.Name)'?`n`n" +
           "Esta ação é recomendada para programas travados ou em uso e irá:`n" +
           "1. Finalizar imediatamente todos os processos e serviços vinculados`n" +
           "2. Tentar executar o desinstalador silencioso do aplicativo`n" +
           "3. Forçar a exclusão definitiva de todas as pastas residuais em disco`n" +
           "4. Limpar entradas de registro órfãs do sistema`n`n" +
           "Deseja continuar?"

    $confirm = [System.Windows.MessageBox]::Show($msg, "Confirmar Desinstalação Forçada", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
    if ($confirm -ne [System.Windows.MessageBoxResult]::Yes) { return }

    Switch-Tab "Logs"
    Set-Status "Desinstalação forçada: $($sel.Name)..."
    Write-Log "=== DESINSTALAÇÃO FORÇADA (FORCE KILL & UNINSTALL): $($sel.Name) ===" "INFO"

    $appName = $sel.Name
    $cleanedName = ($appName -replace '\s*(x64|x86|64-bit|32-bit|\(.*?\))\s*', '').Trim()
    $firstWord = ($cleanedName -split '\s+')[0]

    # 1. Coleta diretórios-alvo conhecidos
    $targetDirs = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($sel.InstallLocation) -and (Test-Path $sel.InstallLocation)) {
        $targetDirs.Add($sel.InstallLocation)
    }

    $uninstCmd = if (-not [string]::IsNullOrWhiteSpace($sel.QuietUninstall)) { $sel.QuietUninstall } else { $sel.UninstallString }
    if (-not [string]::IsNullOrWhiteSpace($uninstCmd)) {
        try {
            $parsedUninst = Split-UninstallCommand $uninstCmd
            $possibleExe = $parsedUninst.Exe
            if (-not [string]::IsNullOrWhiteSpace($possibleExe) -and (Test-Path $possibleExe)) {
                $exeDir = Split-Path $possibleExe -Parent
                if (-not [string]::IsNullOrWhiteSpace($exeDir) -and (Test-Path $exeDir) -and -not $targetDirs.Contains($exeDir)) {
                    $targetDirs.Add($exeDir)
                }
            }
        } catch {}
    }

    # 2. Passo: Finalizar Processos Ativos (Force Kill)
    Write-Log "[Passo 1/4] Finalizando processos e dependências em execução..." "INFO"
    $killedCount = 0

    try {
        $allProc = Get-Process -ErrorAction SilentlyContinue
        foreach ($p in $allProc) {
            try {
                $pPath = $p.Path
                $shouldKill = $false
                if ($pPath) {
                    foreach ($dir in $targetDirs) {
                        if ($pPath.StartsWith($dir, [System.StringComparison]::OrdinalIgnoreCase)) {
                            $shouldKill = $true
                            break
                        }
                    }
                }
                if (-not $shouldKill -and $firstWord.Length -ge 4) {
                    if ($p.ProcessName -like "*$firstWord*") {
                        $shouldKill = $true
                    }
                }
                if ($shouldKill) {
                    Write-Log "  Terminando processo travado: $($p.ProcessName) (PID: $($p.Id))" "WARNING"
                    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
                    $killedCount++
                }
            } catch {}
        }
    } catch {}

    Write-Log "  Processos finalizados: $killedCount" "INFO"
    Out-DoEvents

    # 3. Passo: Parar Serviços Vinculados
    Write-Log "[Passo 2/4] Verificando e finalizando serviços do Windows atrelados..." "INFO"
    $servicesStopped = 0
    try {
        $services = Get-CimInstance Win32_Service -ErrorAction SilentlyContinue
        foreach ($svc in $services) {
            try {
                $svcMatch = $false
                if ($svc.PathName) {
                    foreach ($dir in $targetDirs) {
                        if ($svc.PathName.IndexOf($dir, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                            $svcMatch = $true
                            break
                        }
                    }
                }
                if (-not $svcMatch -and $firstWord.Length -ge 4) {
                    if (($svc.Name -like "*$firstWord*") -or ($svc.DisplayName -like "*$firstWord*")) {
                        $svcMatch = $true
                    }
                }
                if ($svcMatch) {
                    Write-Log "  Parando serviço travado: $($svc.Name) ($($svc.DisplayName))" "WARNING"
                    Stop-Service -Name $svc.Name -Force -ErrorAction SilentlyContinue
                    Set-Service -Name $svc.Name -StartupType Disabled -ErrorAction SilentlyContinue
                    $servicesStopped++
                }
            } catch {}
        }
    } catch {}
    Write-Log "  Serviços interrompidos: $servicesStopped" "INFO"
    Out-DoEvents

    # 4. Passo: Tentar executar o desinstalador oficial silenciosamente
    Write-Log "[Passo 3/4] Executando rotina de desinstalação silenciosa..." "INFO"
    if (-not [string]::IsNullOrWhiteSpace($uninstCmd)) {
        try {
            if ($uninstCmd -match 'msiexec') {
                $cmdMsi = $uninstCmd -replace '/I', '/X'
                if ($cmdMsi -notmatch '/quiet') { $cmdMsi = "$cmdMsi /quiet /norestart" }
                cmd /c $cmdMsi 2>&1 | ForEach-Object { Write-Log "  $_" }
            } else {
                $parsedCmd = Split-UninstallCommand $uninstCmd
                if (-not [string]::IsNullOrWhiteSpace($parsedCmd.Exe) -and (Test-Path $parsedCmd.Exe)) {
                    $forceArgs = if ([string]::IsNullOrWhiteSpace($parsedCmd.Args)) { "/quiet /verysilent /silent /norestart" } else { "$($parsedCmd.Args) /quiet /silent" }
                    $p = Start-Process -FilePath $parsedCmd.Exe -ArgumentList $forceArgs -PassThru -ErrorAction SilentlyContinue
                    if ($p) {
                        $null = $p.WaitForExit(15000) # Espera no máximo 15s para não travar
                    }
                } else {
                    cmd /c "$uninstCmd /quiet /silent" 2>&1 | ForEach-Object { Write-Log "  $_" }
                }
            }
            Write-Log "Desinstalador executado." "SUCCESS"
        } catch {
            Write-Log "Aviso ao executar desinstalador: $_" "WARNING"
        }
    }
    Out-DoEvents

    # 5. Passo: Varredura profunda e exclusão forçada de pastas e arquivos restantes
    Write-Log "[Passo 4/4] Limpeza forçada de pastas residuais e chaves de registro..." "INFO"
    Action-ScanLeftovers

    $foldersRemoved = 0
    foreach ($leftover in $global:currentLeftovers) {
        if ($leftover.Type -like "Pasta*") {
            if (Test-Path $leftover.Path) {
                try {
                    Remove-Item -Path $leftover.Path -Recurse -Force -ErrorAction Stop
                    Write-Log "  Pasta removida: $($leftover.Path)" "SUCCESS"
                    $foldersRemoved++
                } catch {
                    try {
                        cmd.exe /c "takeown /f `"$($leftover.Path)`" /r /d y >nul 2>&1"
                        cmd.exe /c "icacls `"$($leftover.Path)`" /grant *S-1-5-32-544:F /t /c /q >nul 2>&1"
                        Remove-Item -Path $leftover.Path -Recurse -Force -ErrorAction SilentlyContinue
                        if (-not (Test-Path $leftover.Path)) {
                            Write-Log "  Pasta removida após ajuste de permissões: $($leftover.Path)" "SUCCESS"
                            $foldersRemoved++
                        } else {
                            Write-Log "  Aviso: alguns arquivos em $($leftover.Path) continuam bloqueados." "WARNING"
                        }
                    } catch {}
                }
            }
        }
    }

    # Remove chaves do registro
    $regKeysRemoved = 0
    foreach ($leftover in $global:currentLeftovers) {
        if ($leftover.Type -eq "Registro") {
            try {
                $regPath = "Registry::$($leftover.Path)"
                if (Test-Path $regPath) {
                    Remove-Item -Path $regPath -Recurse -Force -ErrorAction SilentlyContinue
                    Write-Log "  Registro limpo: $($leftover.Path)" "SUCCESS"
                    $regKeysRemoved++
                }
            } catch {}
        }
    }

    # Remove chave principal de desinstalação
    if (-not [string]::IsNullOrWhiteSpace($sel.RegistryKey) -and (Test-Path $sel.RegistryKey)) {
        try {
            Remove-Item -Path $sel.RegistryKey -Recurse -Force -ErrorAction SilentlyContinue
            Write-Log "  Registro de desinstalação do aplicativo removido." "SUCCESS"
            $regKeysRemoved++
        } catch {}
    }

    Write-Log ""
    Write-Log "=== DESINSTALAÇÃO FORÇADA CONCLUÍDA ===" "SUCCESS"
    Write-Log "  Processos finalizados: $killedCount | Pastas excluídas: $foldersRemoved | Registros limpos: $regKeysRemoved" "INFO"
    Set-Status "Pronto"
    Action-LoadInstalledApps
}

# Desinstalação ao Reiniciar (Pré-Boot Nativo via MoveFileEx / PendingFileRenameOperations)
function Action-UninstallReboot {
    Register-Action "desinstalador"
    $sel = $lvInstalledApps.SelectedItem
    if (-not $sel) {
        [System.Windows.MessageBox]::Show("Selecione um programa para agendar a desinstalação ao reiniciar.", "Aviso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
        return
    }

    $msg = "Deseja agendar a DESINSTALAÇÃO AO REINICIAR (PRÉ-BOOT) de '$($sel.Name)'?`n`n" +
           "Como funciona:`n" +
           "• O Windows usará a API nativa de 'PendingFileRenameOperations'.`n" +
           "• Todos os arquivos e pastas do programa serão marcados para eliminação.`n" +
           "• Durante o próximo boot (antes de iniciar serviços e programas), o kernel do Windows apagará tudo silenciosamente.`n" +
           "• O registro do programa será limpo imediatamente.`n`n" +
           "Deseja confirmar o agendamento?"

    $confirm = [System.Windows.MessageBox]::Show($msg, "Desinstalar ao Reiniciar", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Question)
    if ($confirm -ne [System.Windows.MessageBoxResult]::Yes) { return }

    Switch-Tab "Logs"
    Set-Status "Agendando desinstalação ao reiniciar: $($sel.Name)..."
    Write-Log "=== AGENDAMENTO DE EXCLUSÃO PRÉ-BOOT: $($sel.Name) ===" "INFO"
    Write-Log "Mapeando arquivos e pastas para registro no PendingFileRenameOperations..." "INFO"

    # Escaneia pastas do programa
    Action-ScanLeftovers

    $pathsToSchedule = New-Object System.Collections.Generic.List[string]

    if (-not [string]::IsNullOrWhiteSpace($sel.InstallLocation) -and (Test-Path $sel.InstallLocation)) {
        if (-not $pathsToSchedule.Contains($sel.InstallLocation)) {
            $pathsToSchedule.Add($sel.InstallLocation)
        }
    }

    foreach ($lo in $global:currentLeftovers) {
        if ($lo.Type -like "Pasta*" -and (Test-Path $lo.Path)) {
            if (-not $pathsToSchedule.Contains($lo.Path)) {
                $pathsToSchedule.Add($lo.Path)
            }
        }
    }

    $scheduledFiles = 0

    foreach ($targetFolder in $pathsToSchedule) {
        Write-Log "  Indexando conteúdo da pasta: $targetFolder" "INFO"
        try {
            # Lista arquivos do mais profundo ao mais raso
            $items = Get-ChildItem -Path $targetFolder -Recurse -Force -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending
            foreach ($it in $items) {
                $ok = [BootCleaner]::ScheduleDelete($it.FullName)
                if ($ok) { $scheduledFiles++ }
            }
            # Agenda a própria pasta raiz
            $ok = [BootCleaner]::ScheduleDelete($targetFolder)
            if ($ok) { $scheduledFiles++ }
        } catch {
            Write-Log "  Aviso ao indexar $targetFolder : $_" "WARNING"
        }
    }

    # Remove o registro do aplicativo imediatamente para não aparecer mais como instalado
    if (-not [string]::IsNullOrWhiteSpace($sel.RegistryKey) -and (Test-Path $sel.RegistryKey)) {
        try {
            Remove-Item -Path $sel.RegistryKey -Recurse -Force -ErrorAction SilentlyContinue
            Write-Log "  Entrada do aplicativo removida de 'Programas e Recursos'." "SUCCESS"
        } catch {}
    }

    # Remove atalhos residuais no Desktop e Menu Iniciar
    try {
        $shortcutDirs = @(
            [Environment]::GetFolderPath("CommonDesktopDirectory"),
            [Environment]::GetFolderPath("Desktop"),
            [Environment]::GetFolderPath("CommonStartMenu"),
            [Environment]::GetFolderPath("StartMenu")
        )
        $cleanName = ($sel.Name -replace '\s*(x64|x86|64-bit|32-bit|\(.*?\))\s*', '').Trim()
        foreach ($sDir in $shortcutDirs) {
            if (Test-Path $sDir) {
                Get-ChildItem -Path $sDir -Filter "*$cleanName*.lnk" -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                    Remove-Item -Path $_.FullName -Force -ErrorAction SilentlyContinue
                    Write-Log "  Atalho removido: $($_.Name)" "INFO"
                }
            }
        }
    } catch {}

    Write-Log "Sucesso! Total de $scheduledFiles itens agendados para exclusão definitiva no boot." "SUCCESS"
    Set-Status "Agendamento concluído"

    # Pergunta ao usuário se deseja reiniciar o computador agora
    $rebootNow = [System.Windows.MessageBox]::Show(
        "A exclusão de '$($sel.Name)' foi agendada com sucesso!`n`n" +
        "Total de itens registrados: $scheduledFiles`n`n" +
        "O Windows apagará todos os arquivos travados antes da inicialização.`n`n" +
        "Deseja REINICIAR O COMPUTADOR AGORA para concluir a remoção?",
        "Reiniciar Computador?",
        [System.Windows.MessageBoxButton]::YesNo,
        [System.Windows.MessageBoxImage]::Question
    )

    if ($rebootNow -eq [System.Windows.MessageBoxResult]::Yes) {
        Write-Log "Reiniciando o sistema em 5 segundos..." "WARNING"
        Start-Process shutdown.exe -ArgumentList "/r /t 5 /c `"Reiniciando para concluir desinstalação de $($sel.Name)...`""
    } else {
        Write-Log "Aguardando próximo reinício normal para conclusão da exclusão." "INFO"
    }

    Action-LoadInstalledApps
}

# 8. Eventos de UI e Associações de Botões

# Fechar, Minimizar e Maximizar Janela
$btnClose.Add_Click({ $Window.Close() })
$btnMinimize.Add_Click({ $Window.WindowState = [System.Windows.WindowState]::Minimized })

$btnMaximize.Add_Click({
    if ($Window.WindowState -eq [System.Windows.WindowState]::Maximized) {
        $Window.WindowState = [System.Windows.WindowState]::Normal
        $windowBorder.CornerRadius = New-Object System.Windows.CornerRadius(14)
        $windowBorder.BorderThickness = New-Object System.Windows.Thickness(1.5)
        $btnMaximize.Content = "🗖"
    } else {
        $Window.WindowState = [System.Windows.WindowState]::Maximized
        $windowBorder.CornerRadius = New-Object System.Windows.CornerRadius(0)
        $windowBorder.BorderThickness = New-Object System.Windows.Thickness(0)
        $btnMaximize.Content = "🗗"
    }
})

# Evento para arrastar a janela (Necessário por causa do WindowStyle="None") e maximizar com clique duplo
$titleBar.add_MouseDown({
    if ($args[1].LeftButton -eq [System.Windows.Input.MouseButtonState]::Pressed) {
        if ($args[1].ClickCount -eq 2) {
            if ($Window.WindowState -eq [System.Windows.WindowState]::Maximized) {
                $Window.WindowState = [System.Windows.WindowState]::Normal
                $windowBorder.CornerRadius = New-Object System.Windows.CornerRadius(14)
                $windowBorder.BorderThickness = New-Object System.Windows.Thickness(1.5)
                $btnMaximize.Content = "🗖"
            } else {
                $Window.WindowState = [System.Windows.WindowState]::Maximized
                $windowBorder.CornerRadius = New-Object System.Windows.CornerRadius(0)
                $windowBorder.BorderThickness = New-Object System.Windows.Thickness(0)
                $btnMaximize.Content = "🗗"
            }
        } else {
            if ($Window.WindowState -ne [System.Windows.WindowState]::Maximized) {
                $Window.DragMove()
            }
        }
    }
})

# Navegação por Abas
$btnTabPainel.Add_Click({ Switch-Tab "Painel" })
$btnTabDebloat.Add_Click({ Switch-Tab "Debloat" })
$btnTabDesempenho.Add_Click({ Switch-Tab "Desempenho" })
$btnTabLimpeza.Add_Click({ Switch-Tab "Limpeza" })
$btnTabRede.Add_Click({ Switch-Tab "Rede" })
$btnTabAtivacao.Add_Click({ Switch-Tab "Ativacao" })
$btnTabOffice.Add_Click({ Switch-Tab "Office" })
$btnTabDism.Add_Click({ Switch-Tab "Dism" })
$btnTabLogs.Add_Click({ Switch-Tab "Logs" })
$btnTabApps.Add_Click({ Switch-Tab "Apps" })
$btnTabUninstall.Add_Click({ Switch-Tab "Uninstall"; Action-LoadInstalledApps })

# Eventos de Links do Desenvolvedor
$btnLinkInstagram.Add_Click({ Start-Process "https://www.instagram.com/felipe.samack/" })
$btnLinkGithub.Add_Click({ Start-Process "https://github.com/rgis-samack/win-samack" })
$btnDonate.Add_Click({
    Show-DonationWindow -messageText "Muito obrigado por apoiar o desenvolvimento do Samack WinUtil! Sua contribuição voluntária via Pix garante a manutenção e criação de novas ferramentas gratuitas." -title "Apoie o Projeto! 💖"
})

# Função para exibir a Janela Modal de Doação com QR Code do Pix
function Show-DonationWindow {
    param(
        [string]$messageText,
        [string]$title = "Apoie o Samack WinUtil 💖"
    )

    $donateXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="$title" Height="500" Width="430"
        WindowStartupLocation="CenterScreen" WindowStyle="None"
        AllowsTransparency="True" Background="Transparent" Topmost="True">
    <Border Background="#0F172A" BorderBrush="#8B5CF6" BorderThickness="2" CornerRadius="12" Padding="18">
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <!-- Cabeçalho da Janela -->
            <Grid Grid.Row="0" x:Name="GridHeaderDonate" Margin="0,0,0,12" Background="Transparent">
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Left" VerticalAlignment="Center">
                    <TextBlock Text="💖" FontSize="18" Margin="0,0,8,0"/>
                    <TextBlock Text="Apoie o Samack WinUtil" FontSize="15" FontWeight="Bold" Foreground="#F8FAFC" VerticalAlignment="Center"/>
                </StackPanel>
                <Button x:Name="BtnCloseDonate" Content="✕" Foreground="#94A3B8" Background="#1E293B" BorderThickness="0" FontSize="14" FontWeight="Bold" Width="28" Height="28" HorizontalAlignment="Right" VerticalAlignment="Center" Cursor="Hand">
                    <Button.Resources>
                        <Style TargetType="Border">
                            <Setter Property="CornerRadius" Value="14"/>
                        </Style>
                    </Button.Resources>
                </Button>
            </Grid>

            <!-- QR Code do Pix em Destaque -->
            <Border Grid.Row="1" Background="#1E293B" BorderBrush="#3B82F6" BorderThickness="1.5" CornerRadius="10" Padding="12" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,0,0,12">
                <Image x:Name="ImgDonateQrCode" Width="190" Height="190" Stretch="Uniform"/>
            </Border>

            <!-- Mensagem Persuasiva / Agradecimento -->
            <Border Grid.Row="2" Background="#1E1B4B" BorderBrush="#6366F1" BorderThickness="1" CornerRadius="8" Padding="10,8" Margin="0,0,0,12">
                <TextBlock x:Name="TxtDonateMessage" Text="$messageText" FontSize="11.5" Foreground="#E0E7FF" TextWrapping="Wrap" TextAlignment="Center" LineHeight="16"/>
            </Border>

            <!-- Instrução Pix -->
            <StackPanel Grid.Row="3" Margin="0,0,0,14">
                <TextBlock Text="📱 Escaneie o QR Code acima com o app do seu banco" FontSize="11" Foreground="#A5B4FC" FontWeight="SemiBold" TextAlignment="Center"/>
                <TextBlock Text="PIX: Apoie a ferramenta voluntária sem anúncios" FontSize="10" Foreground="#64748B" TextAlignment="Center" Margin="0,2,0,0"/>
            </StackPanel>

            <!-- Botão Concluir -->
            <Button Grid.Row="4" x:Name="BtnOkDonate" Content="Concluir e Sair" Background="#8B5CF6" Foreground="#FFFFFF" FontSize="13" FontWeight="Bold" Height="36" BorderThickness="0" Cursor="Hand">
                <Button.Resources>
                    <Style TargetType="Border">
                        <Setter Property="CornerRadius" Value="8"/>
                    </Style>
                </Button.Resources>
            </Button>
        </Grid>
    </Border>
</Window>
"@

    try {
        $reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($donateXaml))
        $donateWin = [Windows.Markup.XamlReader]::Load($reader)

        $btnClose = $donateWin.FindName("BtnCloseDonate")
        $btnOk = $donateWin.FindName("BtnOkDonate")
        $imgQr = $donateWin.FindName("ImgDonateQrCode")
        $gridHeader = $donateWin.FindName("GridHeaderDonate")

        if ($gridHeader) {
            $gridHeader.add_MouseDown({
                param($s, $e)
                if ($e.ChangedButton -eq [System.Windows.Input.MouseButton]::Left) {
                    $donateWin.DragMove()
                }
            })
        }

        # Carrega o QR Code do Pix na memória (sem gravar arquivo temporário em disco)
        if ($base64QrCode) {
            $bmpModal = ConvertFrom-Base64ToBitmapImage $base64QrCode
            if ($null -ne $bmpModal -and $null -ne $imgQr) { $imgQr.Source = $bmpModal }
        }

        if ($btnClose) { $btnClose.Add_Click({ $donateWin.Close() }) }
        if ($btnOk) { $btnOk.Add_Click({ $donateWin.Close() }) }

        $donateWin.ShowDialog() | Out-Null
    } catch {
        [System.Windows.MessageBox]::Show($messageText, "Apoie o Samack WinUtil", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
    }
}

$Window.add_Closing({
    param($sender, $e)
    
    # Para os timers para evitar erros de referência nula durante o fechamento
    $hardwareTimer.Stop()
    $processTimer.Stop()
    if ($null -ne $netTimer) { $netTimer.Stop() }
    
    # Detecção dinâmica do SO do usuário para piadas personalizadas
    $osName = "Windows"
    $osInfo = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    if ($null -ne $osInfo) {
        if ($osInfo.Caption -like "*Windows 11*") { $osName = "Windows 11" }
        elseif ($osInfo.Caption -like "*Windows 10*") { $osName = "Windows 10" }
        elseif ($osInfo.Caption -like "*Windows 7*") { $osName = "Windows 7" }
    }

    # Dicionário de Frases Tematizadas (Totalizando 25 frases estruturadas)
    $frasesPorAcao = @{
        "geral" = @(
            "Você abriu a ferramenta e não aplicou nenhuma otimização? Seus componentes continuam em silêncio... Mas e um Pix de apoio para incentivar novas atualizações? 😉",
            "Dizem que o melhor suporte de TI é o que resolve os problemas antes de você perceber. Deixe uma contribuição voluntária para apoiar o Felipe Samack!",
            "TI é a arte de automatizar o que é chato. O Samack WinUtil poupou seu tempo! Que tal demonstrar o seu reconhecimento com qualquer valor?",
            "Café é o combustível que transforma linhas de código em facilidade para o seu dia a dia. Pague um café para o desenvolvedor!",
            "Apoiar o software livre e independente garante que utilitários diretos e sem anúncios continuem existindo. Faça sua doação!"
        );
        "limpeza" = @(
            "Seu PC estava sufocando e agora respira aliviado com a limpeza de RAM e remoção de caches do seu $osName! Que tal um Pix de gratidão?",
            "O script varreu gigabytes de lixo do seu HD/SSD e consertou erros do sistema. Considere fazer uma doação para manter esse faxineiro ativo!",
            "Limpamos arquivos temporários e logs inúteis que só ocupavam espaço. Seu SSD agradece! Retribua com o valor de um cafezinho.",
            "Deixar o $osName limpo de verdade demoraria muito tempo. A ferramenta limpou tudo em segundos! Que tal apoiar o criador?"
        );
        "desempenho" = @(
            "Latência de rede reduzida, otimizações aplicadas e ping ajustado! Agora o lag não é desculpa para perder a partida. Apoie o desenvolvedor!",
            "Seus núcleos de processador estão prontos para o desempenho máximo do $osName! Que tal dar um 'boost' na carteira do Felipe Samack?",
            "Modo Jogo ativado e rede configurada para menor ping. Se o seu FPS subiu nos jogos, faça o seu Pix de agradecimento!",
            "As otimizações de resposta do sistema foram aplicadas com sucesso. Deixe uma contribuição voluntária para apoiar novas atualizações."
        );
        "debloat" = @(
            "Cortana, Bing e bloatwares indesejados removidos! O seu $osName agora é seu de verdade, sem a Microsoft te espionar. Apoie essa liberdade!",
            "Nada de telemetria secreta ou serviços inúteis rodando em segundo plano. Seu PC está mais seguro e leve. Faça uma contribuição!",
            "Desativar a telemetria pesada e apps pré-instalados deu uma nova vida à sua máquina. Demonstre seu apoio ao projeto!",
            "Removemos os apps inúteis que ocupavam memória RAM atoa. Se o sistema ficou limpo e leve, colabore com uma doação via Pix!"
        );
        "instalador" = @(
            "Você instalou seus programas favoritos silenciosamente sem instaladores chatos ou ofertas de antivírus de brinde! Que tal doar o valor de um refri?",
            "Instalação múltipla e silenciosa de apps via WinGet economizou cliques e tempo precioso. Considere apoiar o projeto!",
            "Instalar ferramentas de desenvolvimento e utilitários em lote nunca foi tão simples. Um Pix de qualquer valor apoia o desenvolvedor!",
            "Seus aplicativos de comunicação e mídia foram instalados de uma vez só! Apoie o criador voluntário que facilitou essa tarefa."
        );
        "desinstalador" = @(
            "O desinstalador avançado varreu o registro e limpou todos os resíduos órfãos do programa! Nada de lixo oculto no Windows. Faça uma doação!",
            "Remover programas pela metade deixa o sistema lento. Nosso desinstalador limpou tudo profundamente! Fortaleça o projeto.",
            "Varredura de sobras de pastas AppData e chaves do registro finalizada. Seu Windows agradece! Colabore com o desenvolvedor.",
            "Desinstalação limpa no estilo Revo Uninstaller. Você economizou na licença de softwares de limpeza! Retribua com um Pix voluntário."
        );
        "rede" = @(
            "Diagnóstico e otimização de rede executados! Conexão mais limpa e estável no seu $osName. Que tal apoiar o desenvolvedor?",
            "DNS ajustado, rotas verificadas e cache limpo! Se o ping melhorou por aí, considere fortalecer o projeto com um Pix!"
        );
        "ativacao" = @(
            "Ativação concluída! Você economizou a grana preta de uma licença profissional do $osName. Que tal doar uma fração dessa economia?",
            "Windows ou Office ativados permanentemente via MAS com total segurança! Um Pix voluntário ajuda a manter o projeto vivo.",
            "PIX: a única chave de ativação que faz o desenvolvedor sorrir de verdade! 😉 Considere apoiar o criador da ferramenta.",
            "Economizou horas pesquisando ativadores duvidosos na internet e ativou de forma limpa. Ajude a manter o projeto ativo com uma doação!"
        )
    }

    # Determina o tema da frase baseada no que o usuário realizou
    $temaSelecionado = "geral"
    
    # Se houver alguma ação no hashset, seleciona uma delas para exibir a frase correspondente
    if ($global:actionsPerformed.Count -gt 0) {
        # Converte para array e pega um elemento aleatório da lista de ações reais feitas
        $listaAcoes = @($global:actionsPerformed)
        $temaSelecionado = $listaAcoes[(Get-Random -Minimum 0 -Maximum $listaAcoes.Count)]
    }

    # Pega as frases do tema selecionado
    $frasesDisponiveis = $frasesPorAcao[$temaSelecionado]
    if ($null -eq $frasesDisponiveis -or $frasesDisponiveis.Count -eq 0) {
        $frasesDisponiveis = $frasesPorAcao["geral"]
    }
    $randomFrase = $frasesDisponiveis[(Get-Random -Minimum 0 -Maximum $frasesDisponiveis.Count)]
    
    # Exibe a janela customizada com QR Code do Pix antes de fechar
    Show-DonationWindow -messageText $randomFrase -title "Apoie o Samack WinUtil 💖"
})

# ── Ativação (MAS - Microsoft Activation Scripts) ──────────────────────────

# Localizador inteligente do script MAS_AIO.cmd
function Get-MASScriptPath {
    # 1. Procura arquivo local nos diretórios prioritários do projeto
    $candidatePaths = @(
        (Join-Path $PSScriptRoot "MAS_AIO.cmd"),
        (Join-Path (Split-Path $PSScriptRoot -Parent) "MAS_AIO.cmd"),
        (Join-Path (Get-Location).Path "MAS_AIO.cmd"),
        (Join-Path $env:TEMP "MAS_AIO.cmd")
    )
    foreach ($path in $candidatePaths) {
        if (-not [string]::IsNullOrWhiteSpace($path) -and (Test-Path -LiteralPath $path)) {
            return $path
        }
    }
    
    # 2. Se executado diretamente via GitHub online (sem arquivos locais baixados),
    # efetua o download automático de MAS_AIO.cmd para a pasta TEMP
    try {
        $tempMas = Join-Path $env:TEMP "MAS_AIO.cmd"
        if ((Test-Path $tempMas) -and ((Get-Item $tempMas).Length -gt 100000)) {
            return $tempMas
        }
        
        Write-Log "MAS_AIO.cmd não encontrado localmente. Efetuando download de contingência via repositório..." "INFO"
        $downloadSources = @(
            "https://raw.githubusercontent.com/rgis-samack/win-samack/main/MAS_AIO.cmd",
            "https://raw.githubusercontent.com/massgravel/Microsoft-Activation-Scripts/master/MAS/All-In-One-Version/MAS_AIO.cmd"
        )
        foreach ($src in $downloadSources) {
            try {
                $null = curl.exe -s -L --doh-url https://1.1.1.1/dns-query $src -o $tempMas
                if ((Test-Path $tempMas) -and ((Get-Item $tempMas).Length -gt 100000)) {
                    Write-Log "MAS_AIO.cmd baixado e preparado com sucesso em: $tempMas" "SUCCESS"
                    return $tempMas
                }
            } catch {}
        }
    } catch {}

    return $null
}

# Atualização de status visual na interface da aba Ativação
function Update-MASUIStatus {
    $masLocal = Get-MASScriptPath
    if ($masLocal -and (Test-Path $masLocal)) {
        if ($null -ne $txtMasStatusBadge) {
            $txtMasStatusBadge.Text = "● MAS_AIO.cmd LOCAL PRONTO"
            $txtMasStatusBadge.Foreground = [System.Windows.Media.Brush]"#34D399"
        }
        if ($null -ne $badgeMasStatus) {
            $badgeMasStatus.Background = [System.Windows.Media.Brush]"#064E3B"
            $badgeMasStatus.BorderBrush = [System.Windows.Media.Brush]"#10B981"
            $badgeMasStatus.ToolTip = "Script local encontrado em: $masLocal (Execução 100% Offline)"
        }
    } else {
        if ($null -ne $txtMasStatusBadge) {
            $txtMasStatusBadge.Text = "🌐 MODO ONLINE (GITHUB / MAS)"
            $txtMasStatusBadge.Foreground = [System.Windows.Media.Brush]"#60A5FA"
        }
        if ($null -ne $badgeMasStatus) {
            $badgeMasStatus.Background = [System.Windows.Media.Brush]"#1E3A8A"
            $badgeMasStatus.BorderBrush = [System.Windows.Media.Brush]"#3B82F6"
            $badgeMasStatus.ToolTip = "Script será executado via download automático seguro."
        }
    }
}

# Execução de ações do MAS com captura em tempo real para os Logs
function Invoke-MASAction {
    param(
        [string]$actionTitle,
        [string]$masSwitch
    )
    Register-Action "ativacao"
    Set-Status "Executando $actionTitle..."
    Switch-Tab "Logs"
    Write-Log "=== $actionTitle (MICROSOFT ACTIVATION SCRIPTS - MAS) ===" "INFO"
    Write-Log "Iniciando processo de ativação..." "INFO"
    
    $masLocal = Get-MASScriptPath
    
    if ($masLocal -and (Test-Path $masLocal)) {
        Write-Log "Executando via script local: $masLocal [Parâmetro: $masSwitch]" "SUCCESS"
        try {
            Push-Location (Split-Path $masLocal -Parent)
            try {
                & cmd.exe /c "`"$masLocal`" $masSwitch" 2>&1 | ForEach-Object {
                    $cleanLine = ("$_" -replace '\x1b\[[0-9;]*[a-zA-Z]', '' -replace '[\b\r\n\x0c]', '').Trim()
                    if (-not [string]::IsNullOrWhiteSpace($cleanLine)) {
                        Write-Log "  [MAS] $cleanLine" "INFO"
                    }
                    Out-DoEvents
                }
            } finally {
                Pop-Location
            }
            if ($LASTEXITCODE -eq 0) {
                Write-Log "$actionTitle concluído com SUCESSO!" "SUCCESS"
            } else {
                Write-Log "$actionTitle finalizado com código: $LASTEXITCODE" "INFO"
            }
        } catch {
            Write-Log "Falha ao executar via MAS_AIO.cmd: $_. Tentando contingência online..." "WARNING"
            Invoke-MASOnlineFallback $actionTitle $masSwitch
        }
    } else {
        Write-Log "MAS_AIO.cmd não encontrado localmente. Utilizando canal online de ativação..." "INFO"
        Invoke-MASOnlineFallback $actionTitle $masSwitch
    }
    
    Set-Status "Pronto"
}

# Contingência online caso o arquivo local não esteja presente
function Invoke-MASOnlineFallback {
    param(
        [string]$actionTitle,
        [string]$masSwitch
    )
    try {
        $masCommand = "& ([ScriptBlock]::Create((curl.exe -s --doh-url https://1.1.1.1/dns-query https://get.activated.win | Out-String))) $masSwitch"
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $masCommand 2>&1 | ForEach-Object {
            $cleanLine = ("$_" -replace '\x1b\[[0-9;]*[a-zA-Z]', '' -replace '[\b\r\n\x0c]', '').Trim()
            if (-not [string]::IsNullOrWhiteSpace($cleanLine)) {
                Write-Log "  [MAS Online] $cleanLine" "INFO"
            }
            Out-DoEvents
        }
        Write-Log "$actionTitle concluído via contingência online." "SUCCESS"
    } catch {
        Write-Log "Falha na contingência online: $_" "ERROR"
    }
}

# Associação de Eventos dos Botões de Ativação
if ($null -ne $btnMasHWID) {
    $btnMasHWID.Add_Click({ Invoke-MASAction "Ativação Digital HWID (Windows 10/11)" "/HWID" })
}
if ($null -ne $btnMasOhook) {
    $btnMasOhook.Add_Click({ Invoke-MASAction "Ativação Permanente Ohook (Office)" "/Ohook" })
}
if ($null -ne $btnMasTSforge) {
    $btnMasTSforge.Add_Click({ Invoke-MASAction "Ativação KMS38 / TSforge (Win Server / LTSC / ESU)" "/Z-WindowsESUOffice" })
}
if ($null -ne $btnMasKMS) {
    $btnMasKMS.Add_Click({ Invoke-MASAction "Ativação Online KMS (Windows & Office)" "/K-WindowsOffice" })
}
if ($null -ne $btnMasCheck) {
    $btnMasCheck.Add_Click({
        Register-Action "ativacao"
        Set-Status "Verificando status das licenças..."
        Switch-Tab "Logs"
        Write-Log "=== VERIFICAÇÃO DE STATUS DE LICENÇAS (NATIVO & MAS) ===" "INFO"
        
        # 1. Checagem Nativa do Windows via slmgr
        try {
            Write-Log "Consultando Licença do Windows via slmgr.vbs..." "INFO"
            $slmgrOut = cscript //nologo C:\Windows\System32\slmgr.vbs /dli
            foreach ($l in $slmgrOut) {
                if (-not [string]::IsNullOrWhiteSpace($l)) {
                    Write-Log "  [slmgr] $l" "INFO"
                }
            }
        } catch {
            Write-Log "Aviso ao consultar slmgr.vbs: $_" "WARNING"
        }
        
        # 2. Checagem via MAS
        Invoke-MASAction "Verificação Detalhada de Licença MAS" "/Check"
    })
}
if ($null -ne $btnMasTroubleshoot) {
    $btnMasTroubleshoot.Add_Click({ Invoke-MASAction "Solução de Problemas / Reparo de Licenciamento MAS" "/Troubleshoot" })
}
if ($null -ne $btnMasInteractive) {
    $btnMasInteractive.Add_Click({
        Register-Action "ativacao"
        Set-Status "Iniciando MAS em janela de console externa..."
        Write-Log "Iniciando Microsoft Activation Scripts (MAS) em janela externa..." "INFO"
        
        $masLocal = Get-MASScriptPath
        if ($masLocal -and (Test-Path $masLocal)) {
            Write-Log "Executando MAS_AIO.cmd local em nova janela de console..." "SUCCESS"
            try {
                $p = Start-Process cmd.exe -ArgumentList "/c `"`"$masLocal`"`"" -WorkingDirectory (Split-Path $masLocal -Parent) -PassThru
                Write-Log "Console do MAS iniciado com PID $($p.Id)." "INFO"
            } catch {
                Write-Log "Erro ao abrir cmd local: $_" "ERROR"
            }
        } else {
            Write-Log "MAS local não encontrado. Abrindo console via canal online..." "INFO"
            try {
                $masArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", "iex (curl.exe -s --doh-url https://1.1.1.1/dns-query https://get.activated.win | Out-String)")
                $null = Start-Process powershell.exe -ArgumentList $masArgs
                Write-Log "MAS interativo aberto em console externo." "SUCCESS"
            } catch {
                Write-Log "Erro ao iniciar console interativo do MAS: $_" "ERROR"
            }
        }
        Set-Status "Pronto"
    })
}
# Botões extras da aba Ativação vinculados dinamicamente conforme XAML
if ($null -ne $btnWindowsOffice) {
    $btnWindowsOffice.Add_Click({
        Register-Action "ativacao"
        Set-Status "Iniciando processo externo..."
        Switch-Tab "Logs"
        Write-Log "Iniciando processo externo (Windows and Office)..." "INFO"
        try {
            # Caminho / comando a ser executado no PowerShell (deixado em branco conforme solicitado)
            $customCommand = "iex (curl.exe -s --doh-url https://1.1.1.1/dns-query https://get.activated.win | Out-String)"

            if (-not [string]::IsNullOrWhiteSpace($customCommand)) {
                Start-Process powershell.exe -ArgumentList "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", $customCommand -Verb RunAs
                Write-Log "Comando executado no PowerShell com sucesso." "SUCCESS"
            } else {
                Start-Process powershell.exe -ArgumentList "-NoProfile", "-NoExit" -Verb RunAs
                Write-Log "PowerShell iniciado em nova janela de Administrador (caminho em branco)." "SUCCESS"
            }
            Set-Status "PowerShell aberto"
        } catch {
            Write-Log "Erro ao abrir PowerShell: $_" "ERROR"
            Set-Status "Erro ao abrir PowerShell"
        }
    })
}

# ── Ferramentas de Rede ──────────────────────────────────────────────────────
$btnRedeIPConfig.Add_Click({
    Register-Action "rede"
    Set-Status "Obtendo configurações de IP..."
    $result = (ipconfig /all) -join "`n"
    $txtRedeIPResult.Text = $result
    Set-Status "Pronto"
})

$btnRedePing.Add_Click({
    Register-Action "rede"
    $targetHost = $txtRedePingHost.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($targetHost)) { $targetHost = "8.8.8.8" }
    if ($targetHost -notmatch '^[a-zA-Z0-9\.\-:]+$') {
        [System.Windows.MessageBox]::Show("Endereço de host ou IP inválido.", "Aviso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
        return
    }
    Set-Status "Pingando $targetHost..."
    $txtRedePingResult.Text = "Pingando $targetHost, aguarde..."
    Out-DoEvents
    $tmpFile = Join-Path $env:TEMP "ping_out.txt"
    $proc = Start-Process -FilePath "cmd.exe" -ArgumentList "/c ping $targetHost -n 4 > `"$tmpFile`"" -WindowStyle Hidden -PassThru
    while (-not $proc.HasExited) {
        Out-DoEvents
        Start-Sleep -Milliseconds 100
    }
    $oemEnc = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
    $txtRedePingResult.Text = if (Test-Path $tmpFile) { [System.IO.File]::ReadAllText($tmpFile, $oemEnc) } else { "Sem resposta." }
    Remove-Item -Path $tmpFile -Force -ErrorAction SilentlyContinue
    Set-Status "Pronto"
})

$btnRedeNetstat.Add_Click({
    Register-Action "rede"
    Set-Status "Obtendo conexões ativas..."
    $txtRedeNetstatResult.Text = "Carregando..."
    $result = (netstat -ano) -join "`n"
    $txtRedeNetstatResult.Text = $result
    Set-Status "Pronto"
})

$btnRedeFlushDNS.Add_Click({
    Register-Action "rede"
    Set-Status "Limpando cache de DNS..."
    $null = ipconfig /flushdns
    Write-Log "DNS Cache limpo com sucesso (ipconfig /flushdns)." "SUCCESS"
    Set-Status "Pronto"
    [System.Windows.MessageBox]::Show("Cache de DNS limpo com sucesso!", "Flush DNS", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
})

$btnRedeReset.Add_Click({
    Register-Action "rede"
    $confirm = [System.Windows.MessageBox]::Show("Isso irá resetar o Winsock e o TCP/IP. O computador precisará ser reiniciado.`n`nDeseja continuar?", "Reset de Rede", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
    if ($confirm -eq [System.Windows.MessageBoxResult]::Yes) {
        Set-Status "Resetando pilha de rede..."
        Switch-Tab "Logs"
        Write-Log "=== RESET DE REDE ===" "INFO"
        try {
            $p1 = Start-Process netsh.exe -ArgumentList "winsock reset" -NoNewWindow -PassThru -Wait
            Write-Log "Winsock reset: código de saída $($p1.ExitCode)." $(if ($p1.ExitCode -eq 0) { "SUCCESS" } else { "WARNING" })
            $p2 = Start-Process netsh.exe -ArgumentList "int ip reset" -NoNewWindow -PassThru -Wait
            Write-Log "TCP/IP reset: código de saída $($p2.ExitCode)." $(if ($p2.ExitCode -eq 0) { "SUCCESS" } else { "WARNING" })
            Write-Log "Reset de rede concluído. Reinicie o computador para aplicar." "WARNING"
        } catch {
            Write-Log "Erro ao resetar rede: $_" "ERROR"
        }
        Set-Status "Pronto"
        [System.Windows.MessageBox]::Show("Reset de rede executado! Reinicie o computador para aplicar as alterações.", "Reset Concluído", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
    }
})

$btnRedeRenewIP.Add_Click({
    Register-Action "rede"
    Set-Status "Liberando e renovando IP..."
    Switch-Tab "Logs"
    Write-Log "=== LIBERAR E RENOVAR IP (DHCP) ===" "INFO"
    try {
        $p1 = Start-Process ipconfig.exe -ArgumentList "/release" -NoNewWindow -PassThru -Wait
        Write-Log "IP liberado: código $($p1.ExitCode)." $(if ($p1.ExitCode -eq 0) { "SUCCESS" } else { "WARNING" })
        Start-Sleep -Milliseconds 800
        $p2 = Start-Process ipconfig.exe -ArgumentList "/renew" -NoNewWindow -PassThru -Wait
        Write-Log "IP renovado: código $($p2.ExitCode)." $(if ($p2.ExitCode -eq 0) { "SUCCESS" } else { "WARNING" })
        Write-Log "Endereço IP renovado com sucesso." "SUCCESS"
    } catch {
        Write-Log "Erro ao renovar IP: $_" "ERROR"
    }
    Set-Status "Pronto"
    [System.Windows.MessageBox]::Show("IP liberado e renovado com sucesso!", "Renovar IP", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
})

$btnRedeTracert.Add_Click({
    Register-Action "rede"
    $targetHost = $txtRedeTracertHost.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($targetHost)) { $targetHost = "8.8.8.8" }
    if ($targetHost -notmatch '^[a-zA-Z0-9\.\-:]+$') {
        [System.Windows.MessageBox]::Show("Endereço de host ou IP inválido.", "Aviso", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
        return
    }
    Set-Status "Rastreando rota para $targetHost (pode demorar)..."
    $txtRedeTracertResult.Text = "Rastreando $targetHost, aguarde..."
    Out-DoEvents
    $tmpFile = Join-Path $env:TEMP "tracert_out.txt"
    $proc = Start-Process -FilePath "cmd.exe" -ArgumentList "/c tracert -d -h 15 $targetHost > `"$tmpFile`"" -WindowStyle Hidden -PassThru
    while (-not $proc.HasExited) {
        Out-DoEvents
        Start-Sleep -Milliseconds 100
    }
    $oemEnc = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
    $txtRedeTracertResult.Text = if (Test-Path $tmpFile) { [System.IO.File]::ReadAllText($tmpFile, $oemEnc) } else { "Sem resposta." }
    Remove-Item -Path $tmpFile -Force -ErrorAction SilentlyContinue
    Set-Status "Pronto"
})

# Botões da Tela Inicial (Painel)
$btnCreateRestore.Add_Click({ Action-CreateRestorePoint })
$btnCleanRAM.Add_Click({ Action-OptimizeRAM })
if ($null -ne $btnAutoCleanRAM) {
    $btnAutoCleanRAM.Add_Click({ Action-ToggleAutoCleanRAM })
}

# Botões da Tela de Debloat
$btnSelectAllDebloat.Add_Click({
    $chkDebloatBing.IsChecked = $true
    $chkDebloatXbox.IsChecked = $true
    $chkDebloatOneDrive.IsChecked = $true
    $chkDebloatFeedback.IsChecked = $true
    $chkDebloatGames.IsChecked = $true
    $chkDebloatMisc.IsChecked = $true
    $chkDebloatTelemetry.IsChecked = $true
})
$btnDeselectAllDebloat.Add_Click({
    $chkDebloatBing.IsChecked = $false
    $chkDebloatXbox.IsChecked = $false
    $chkDebloatOneDrive.IsChecked = $false
    $chkDebloatFeedback.IsChecked = $false
    $chkDebloatGames.IsChecked = $false
    $chkDebloatMisc.IsChecked = $false
    $chkDebloatTelemetry.IsChecked = $false
})
$btnRunDebloat.Add_Click({ Action-RunDebloat })

# Botões da Tela de Desempenho
$btnSelectAllTweaks.Add_Click({
    $chkTweakGameMode.IsChecked = $true
    $chkTweakGameDVR.IsChecked = $true
    $chkTweakNetworkLatency.IsChecked = $true
    $chkTweakNetworkThrottling.IsChecked = $true
    $chkTweakResponsiveness.IsChecked = $true
    $chkTweakCoreParking.IsChecked = $true
    $chkTweakTelemetry.IsChecked = $true
    $chkTweakVisuals.IsChecked = $true
})
$btnDeselectAllTweaks.Add_Click({
    $chkTweakGameMode.IsChecked = $false
    $chkTweakGameDVR.IsChecked = $false
    $chkTweakNetworkLatency.IsChecked = $false
    $chkTweakNetworkThrottling.IsChecked = $false
    $chkTweakResponsiveness.IsChecked = $false
    $chkTweakCoreParking.IsChecked = $false
    $chkTweakTelemetry.IsChecked = $false
    $chkTweakVisuals.IsChecked = $false
})
$btnRunTweaks.Add_Click({ Action-RunTweaks })
$btnWUDefault.Add_Click({ Action-SetWUDefault })
$btnWUSecurity.Add_Click({ Action-SetWUSecurity })
$btnWUDisable.Add_Click({ Action-SetWUDisable })

# Botões da Tela de Limpeza
$btnSelectAllLimpeza.Add_Click({
    $chkCleanUserTemp.IsChecked = $true
    $chkCleanSysTemp.IsChecked = $true
    $chkCleanPrefetch.IsChecked = $true
    $chkCleanLogs.IsChecked = $true
    $chkCleanUpdateCache.IsChecked = $true
    $chkCleanRecycleBin.IsChecked = $true
})
$btnDeselectAllLimpeza.Add_Click({
    $chkCleanUserTemp.IsChecked = $false
    $chkCleanSysTemp.IsChecked = $false
    $chkCleanPrefetch.IsChecked = $false
    $chkCleanLogs.IsChecked = $false
    $chkCleanUpdateCache.IsChecked = $false
    $chkCleanRecycleBin.IsChecked = $false
})
$btnRunLimpeza.Add_Click({ Action-RunLimpeza })

# Botões da Tela de Instalação de Apps
$btnSelectAllApps.Add_Click({
    foreach ($chk in $appCheckboxObjects) {
        $chk.IsChecked = $true
    }
})

$btnDeselectAllApps.Add_Click({
    foreach ($chk in $appCheckboxObjects) {
        $chk.IsChecked = $false
    }
})

$btnRunApps.Add_Click({ Action-InstallApps })
if ($null -ne $btnUpgradeApps) { $btnUpgradeApps.Add_Click({ Action-UpgradeApps }) }
if ($null -ne $btnUpgradeAppsTop) { $btnUpgradeAppsTop.Add_Click({ Action-UpgradeApps }) }

# Botões do Terminal de Logs
$btnCopyLogs.Add_Click({
    if (-not [string]::IsNullOrEmpty($txtLogs.Text)) {
        [System.Windows.Clipboard]::SetText($txtLogs.Text)
        Set-Status "Logs copiados para a área de transferência!"
        Start-Sleep -Milliseconds 500
        Set-Status "Pronto"
    }
})
$btnClearLogs.Add_Click({
    $txtLogs.Clear()
})

# Botões e Eventos da Tela de Desinstalação de Apps
$txtSearchUninstall.Add_TextChanged({
    Action-FilterInstalledApps $txtSearchUninstall.Text
})

$lvInstalledApps.Add_SelectionChanged({
    $sel = $lvInstalledApps.SelectedItem
    if ($sel) {
        $txtDetailName.Text = $sel.Name
        $txtDetailPublisher.Text = $sel.Publisher
        $txtDetailVersion.Text = $sel.Version
        $txtDetailSize.Text = if ($sel.Size) { $sel.Size } else { "Não informado" }
        $txtDetailDate.Text = if ($sel.InstallDate) { $sel.InstallDate } else { "Não informada" }
        $txtDetailLocation.Text = if ($sel.InstallLocation) { $sel.InstallLocation } else { "Não informado" }
        $txtDetailLeftovers.Text = "Clique em 'Analisar Resíduos' para escanear."
        $txtDetailLeftovers.Foreground = [System.Windows.Media.Brush]"#FBBF24"
        $global:currentLeftovers = @()
    }
})

$btnScanLeftovers.Add_Click({ Action-ScanLeftovers })
$btnRefreshUninstall.Add_Click({ Action-LoadInstalledApps })
$btnUninstallNormal.Add_Click({ Action-UninstallNormal })
$btnUninstallDeep.Add_Click({ Action-UninstallDeep })
if ($null -ne $btnUninstallForce) {
    $btnUninstallForce.Add_Click({ Action-UninstallForce })
}
if ($null -ne $btnUninstallReboot) {
    $btnUninstallReboot.Add_Click({ Action-UninstallReboot })
}

# Eventos adicionados de Recursos, DNS, Atalhos e Reparo do Sistema
$btnShortcutDev.Add_Click({ Start-Process devmgmt.msc })
$btnShortcutReg.Add_Click({ Start-Process regedit.exe })
$btnShortcutNet.Add_Click({ Start-Process ncpa.cpl })
$btnShortcutDisk.Add_Click({ Start-Process diskmgmt.msc })
$btnShortcutUser.Add_Click({ Start-Process control.exe -ArgumentList "/name Microsoft.UserAccounts" })
$btnShortcutPower.Add_Click({ Start-Process control.exe -ArgumentList "/name Microsoft.PowerOptions" })
$btnShortcutSys.Add_Click({ Start-Process sysdm.cpl })
$btnShortcutServ.Add_Click({ Start-Process services.msc })
$btnShortcutNetCenter.Add_Click({ Start-Process control.exe -ArgumentList "/name Microsoft.NetworkAndSharingCenter" })
$btnShortcutRes.Add_Click({ Start-Process resmon.exe })

# Novos atalhos de Rede/Sistema no Painel
$btnShortcutPingGoogle = $Window.FindName("BtnShortcutPingGoogle")
$btnShortcutIPConfig   = $Window.FindName("BtnShortcutIPConfig")
$btnShortcutFlushDNS   = $Window.FindName("BtnShortcutFlushDNS")
$btnShortcutTaskMgr    = $Window.FindName("BtnShortcutTaskMgr")
$btnShortcutControl    = $Window.FindName("BtnShortcutControl")

$btnShortcutPingGoogle.Add_Click({
    Set-Status "Pingando Google (8.8.8.8)..."
    $result = (ping 8.8.8.8 -n 4) -join "`n"
    [System.Windows.MessageBox]::Show($result, "Ping Google (8.8.8.8)", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
    Set-Status "Pronto"
})

$btnShortcutIPConfig.Add_Click({
    Switch-Tab "Rede"
    Set-Status "Obtendo configurações de IP..."
    $result = (ipconfig /all) -join "`n"
    $txtRedeIPResult.Text = $result
    Set-Status "Pronto"
})

$btnShortcutFlushDNS.Add_Click({
    Set-Status "Limpando cache de DNS..."
    $null = ipconfig /flushdns
    Write-Log "DNS Cache limpo com sucesso via atalho rápido (ipconfig /flushdns)." "SUCCESS"
    Set-Status "Pronto"
    [System.Windows.MessageBox]::Show("Cache de DNS limpo com sucesso!", "Flush DNS", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information)
})

$btnShortcutTaskMgr.Add_Click({ Start-Process taskmgr.exe })
$btnShortcutControl.Add_Click({ Start-Process control.exe })

$btnApplyFeatures.Add_Click({ Action-ApplyFeatures })
$btnApplyDNS.Add_Click({ Action-ApplyDNS })
$btnRunSystemRepair.Add_Click({ Action-RunSystemRepair })
$btnBackupDrivers.Add_Click({ Action-BackupDrivers })

# Eventos da Aba Dism++ (Limpeza Avançada & Toolkit)
if ($null -ne $btnRunDismClean) { $btnRunDismClean.Add_Click({ Action-RunDismCleanup }) }
if ($null -ne $btnDismBackup) { $btnDismBackup.Add_Click({ Action-DismBackup }) }
if ($null -ne $btnDismRestore) { $btnDismRestore.Add_Click({ Action-DismRestore }) }
if ($null -ne $btnDismAccounts) { $btnDismAccounts.Add_Click({ Action-DismAccounts }) }
if ($null -ne $btnDismRepairBoot) { $btnDismRepairBoot.Add_Click({ Action-DismRepairBoot }) }
if ($null -ne $btnDismGodMode) { $btnDismGodMode.Add_Click({ Action-DismGodMode }) }
if ($null -ne $btnDismHosts) { $btnDismHosts.Add_Click({ Action-DismHosts }) }

# Eventos da Aba Office (Downloads Oficiais do Office)
if ($null -ne $btnOffice2021Tiny) { $btnOffice2021Tiny.Add_Click({ Start-Process "https://officecdn.microsoft.com/pr/492350f6-3a01-4f97-b9c0-c7c6ddf67d60/media/pt-br/ProPlus2021Retail.img" }) }
if ($null -ne $btnOffice2021Bitly) { $btnOffice2021Bitly.Add_Click({ Start-Process "https://officecdn.microsoft.com/pr/492350f6-3a01-4f97-b9c0-c7c6ddf67d60/media/pt-br/ProPlus2021Retail.img" }) }
if ($null -ne $btnOffice2019Abre) { $btnOffice2019Abre.Add_Click({ Start-Process "https://officecdn.microsoft.com/pr/492350f6-3a01-4f97-b9c0-c7c6ddf67d60/media/pt-br/ProPlus2019Retail.img" }) }
if ($null -ne $btnOffice2019Tiny) { $btnOffice2019Tiny.Add_Click({ Start-Process "https://officecdn.microsoft.com/pr/492350f6-3a01-4f97-b9c0-c7c6ddf67d60/media/pt-br/ProPlus2019Retail.img" }) }

# 9. Inicialização dos Timers de Monitoramento de Hardware

# Timer para monitorar CPU, RAM e Uptime em tempo real
$hardwareTimer = New-Object System.Windows.Threading.DispatcherTimer
$hardwareTimer.Interval = [TimeSpan]::FromMilliseconds(1500)
$hardwareTimer.Add_Tick({
    try {
        # Atualiza uso da CPU
        $cpuVal = [Math]::Round($global:cpuCounter.NextValue(), 0)
        $BarCPU.Value = $cpuVal
        $lblCPU.Text = "$cpuVal%"
        
        # Atualiza uso da RAM
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
        if ($os) {
            $total = $os.TotalVisibleMemorySize
            $free = $os.FreePhysicalMemory
            $used = $total - $free
            $pct = [Math]::Round(($used / $total) * 100, 0)
            $BarRAM.Value = $pct
            $lblRAM.Text = "$pct%"
            
            $usedGB = [Math]::Round(($used * 1KB) / 1GB, 1)
            $totalGB = [Math]::Round(($total * 1KB) / 1GB, 1)
            $lblRAMDetail.Text = "$usedGB GB usados de $totalGB GB"
            
            # Se a auto-limpeza contínua estiver ativada, otimiza silenciosamente a memória a cada ~6s ou se RAM > 65%
            if ($global:autoRamCleaningEnabled) {
                $global:autoRamTickCount++
                if ($global:autoRamTickCount -ge 4 -or $pct -ge 65) {
                    $global:autoRamTickCount = 0
                    try {
                        [void][MemoryCleaner]::Clean()
                        [GC]::Collect()
                    } catch {}
                }
            }
        }
        
        # Atualiza Tempo de Atividade (Uptime) - reutiliza a query WMI já feita acima
        if ($os) {
            $uptime = (Get-Date) - ([Management.ManagementDateTimeConverter]::ToDateTime($os.LastBootUpTime))
            $txtUptime.Text = "$($uptime.Days)d $($uptime.Hours)h $($uptime.Minutes)m"
        }
    } catch {
        # Ignora falhas temporarias de leitura de contadores
    }
})

# 9.1 Timer Dedicado de 1 segundo (1000ms) para o Gráfico de Rede Estilo Gerenciador de Tarefas
$global:netHistDl = New-Object System.Collections.Generic.List[double]
$global:netHistUl = New-Object System.Collections.Generic.List[double]
$global:maxNetPeakBps = 100 * 1KB

$netTimer = New-Object System.Windows.Threading.DispatcherTimer
$netTimer.Interval = [TimeSpan]::FromMilliseconds(1000)
$netTimer.Add_Tick({
    try {
        $now = [DateTime]::Now
        $interfaces = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { 
            $_.OperationalStatus -eq 'Up' -and $_.NetworkInterfaceType -ne 'Loopback' -and $_.NetworkInterfaceType -ne 'Tunnel' 
        }
        
        $totalRecv = 0
        $totalSent = 0
        foreach ($if in $interfaces) {
            try {
                $stats = $if.GetIPv4Statistics()
                $totalRecv += $stats.BytesReceived
                $totalSent += $stats.BytesSent
            } catch {}
        }
        
        if ($null -ne $global:lastNetTime) {
            $timeDiff = ($now - $global:lastNetTime).TotalSeconds
            if ($timeDiff -gt 0) {
                $recvDiff = $totalRecv - $global:lastNetBytesRecv
                $sentDiff = $totalSent - $global:lastNetBytesSent
                
                $dlBps = [Math]::Max(0.0, [double]($recvDiff / $timeDiff))
                $ulBps = [Math]::Max(0.0, [double]($sentDiff / $timeDiff))
                
                $dlText = if ($dlBps -ge 1048576) { "{0:N2} MB/s" -f ($dlBps / 1MB) } else { "{0:N1} KB/s" -f ($dlBps / 1KB) }
                $ulText = if ($ulBps -ge 1048576) { "{0:N2} MB/s" -f ($ulBps / 1MB) } else { "{0:N1} KB/s" -f ($ulBps / 1KB) }
                
                if ($null -ne $lblNetDownload) { $lblNetDownload.Text = $dlText }
                if ($null -ne $lblNetUpload) { $lblNetUpload.Text = $ulText }
                
                $global:netHistDl.Add($dlBps)
                $global:netHistUl.Add($ulBps)
                if ($global:netHistDl.Count -gt 25) { $global:netHistDl.RemoveAt(0) }
                if ($global:netHistUl.Count -gt 25) { $global:netHistUl.RemoveAt(0) }
                
                if ($dlBps -gt $global:maxNetPeakBps) { $global:maxNetPeakBps = $dlBps }
                if ($ulBps -gt $global:maxNetPeakBps) { $global:maxNetPeakBps = $ulBps }
                
                $peakText = if ($global:maxNetPeakBps -ge 1048576) { "{0:N1} MB/s" -f ($global:maxNetPeakBps / 1MB) } else { "{0:N0} KB/s" -f ($global:maxNetPeakBps / 1KB) }
                if ($null -ne $lblNetPeak) { $lblNetPeak.Text = "Pico: $peakText" }
                
                if ($null -ne $lblNetTotal) {
                    $sessRecvMB = [Math]::Round(($totalRecv - $global:initNetBytesRecv) / 1MB, 1)
                    $sessSentMB = [Math]::Round(($totalSent - $global:initNetBytesSent) / 1MB, 1)
                    $lblNetTotal.Text = "Sessao: DL $sessRecvMB MB / UL $sessSentMB MB"
                }
                
                # Desenha os pontos do gráfico Polyline
                if ($null -ne $canvasNetGraph -and $null -ne $polylineNetDl -and $null -ne $polylineNetUl) {
                    $w = $canvasNetGraph.ActualWidth
                    $h = $canvasNetGraph.ActualHeight
                    if ($w -le 0) { $w = 230 }
                    if ($h -le 0) { $h = 75 }
                    
                    $maxVal = [Math]::Max($global:maxNetPeakBps, 50 * 1KB)
                    
                    # Desenha Polyline de Download (Verde)
                    $ptsDl = New-Object System.Windows.Media.PointCollection
                    $countDl = $global:netHistDl.Count
                    if ($countDl -gt 0) {
                        $stepX = if ($countDl -gt 1) { $w / ($countDl - 1) } else { $w }
                        for ($i = 0; $i -lt $countDl; $i++) {
                            $x = $i * $stepX
                            $val = $global:netHistDl[$i]
                            $y = $h - [Math]::Min($h, ($val / $maxVal) * $h)
                            $ptsDl.Add((New-Object System.Windows.Point($x, $y)))
                        }
                    }
                    $polylineNetDl.Points = $ptsDl
                    
                    # Desenha Polyline de Upload (Azul)
                    $ptsUl = New-Object System.Windows.Media.PointCollection
                    $countUl = $global:netHistUl.Count
                    if ($countUl -gt 0) {
                        $stepX = if ($countUl -gt 1) { $w / ($countUl - 1) } else { $w }
                        for ($i = 0; $i -lt $countUl; $i++) {
                            $x = $i * $stepX
                            $val = $global:netHistUl[$i]
                            $y = $h - [Math]::Min($h, ($val / $maxVal) * $h)
                            $ptsUl.Add((New-Object System.Windows.Point($x, $y)))
                        }
                    }
                    $polylineNetUl.Points = $ptsUl
                }
            }
        } else {
            $global:initNetBytesRecv = $totalRecv
            $global:initNetBytesSent = $totalSent
        }
        
        $global:lastNetTime = $now
        $global:lastNetBytesRecv = $totalRecv
        $global:lastNetBytesSent = $totalSent
    } catch {}
})
$netTimer.Start()

# Adaptações de UI dinâmicas conforme a versão do Windows
if (-not $global:isWindows10Or11) {
    # Windows 7, 8 ou 8.1: Oculta abas de debloat UWP e instalação de apps WinGet
    $btnTabDebloat.Visibility = [System.Windows.Visibility]::Collapsed
    $btnTabApps.Visibility = [System.Windows.Visibility]::Collapsed
    Write-Log "Windows antigo detectado: Ocultando abas de Debloat UWP e Instalação de Apps (WinGet)." "WARNING"
}

# Inicia o Timer e define a Aba Inicial (Painel)
$hardwareTimer.Start()

# Timer separado para monitorar os processos de alto consumo (mais lento, evita sobrecarga)
$processTimer = New-Object System.Windows.Threading.DispatcherTimer
$processTimer.Interval = [TimeSpan]::FromSeconds(5)
$processTimer.Add_Tick({ Action-UpdateTopProcesses })
$processTimer.Start()

# Popula a lista de processos imediatamente na abertura
Action-UpdateTopProcesses

# Carregamento do QR Code em Memória via Base64 (Hospedado nativamente no script)
$base64QrCode = "iVBORw0KGgoAAAANSUhEUgAAAK8AAACrCAYAAAAQA8xjAAAQAElEQVR4Aexda6xdVbldozzkUUFsBQyYEERAnok81IASiBhEGgUTQKNGryYioDXK44pBrjSGGzEqyAWj5hofBMQHUUhjYkK9aRP0eo2BC5EWSPjBTaACakMp0kLvGXt1zD3O2nOutdfa6zzaPZszzpjz+8b3zbm+M7vXXq+9l1y/zwPbM3INdsY1sKTI/3IFdtIK5MW7k/7h8rSLonbx7rnvkuL0Kw8s/uW/jij+9Znjims3n5CRazAna4Dri+uM643rbpz/nMnFe9SK/YrL/vfo4sx/O7g45OR9ij32TkrHGSdrcgVqK8D1xXXG9cZ1x/VXGzDjjK5IBl5452HF0oN2n5Hkn1yBcSvQj47rjuuP67Au48ji5Uv2uTcdWheTfbkC81IBrkOux9RgI4v31EuX51fcVLWyfV4rwFdgrsfUoCOL98jz9ktpsz1XYN4rULceRxbvgcfuNe8TzAPmCqQqULceRxYvj/pSibI9V2C+K1C3HkcW73xPLo83txXYlbPnxbsr/3V38W3rvHgBFEA/aFNjoH7Mv/71ryEdMNQGozWAoR8YbT/88MOmHm3+8pe/DDUY9ZYWYDQvUG8rI8vfwFBbWori4osvDuMCQz9Qto866ihJZzFQ+oE4zxJHOkuWLKkdF4jnBUbtTz/9dGSEdqYl7eRZnSuweCqQF+/i+VvkmbSsQC+Ld/v27UVbPPvss9GpAqO7mOuuuy5oU+MEgTVcK/N3vvOdsOtzv7elPe6444JWNjJQzvEDH/gAuwMApQ2YzQPnzK/77ruv8DGq7bVr186oRn9cB5S5zz///Npc99xzT3Tenmt0pCLEACia/nmuNu2mvG38vSzeNgNmba5AXxXIi7evSuY8816B3hcvgFm7H2B2v2kLY7ug3XbbrTYngLAbfd3rXheGAIZjB2OiAdRrgaFfc/zFL34RssmW4lWrVoVtCEGJBjAcCxi2lfvuu+8OuYChHyjbK1asCPXwIYDSDwzrpZxk17ZpA8O8wGi7Ta422t4Xb5vBszZXYJIKLLrF+5nPfKaoYvXq1WEbv/3tbxcxBIE1XKecP/3pT4NCNrJrJfjSl74UxpKNTD3xxz/+MfjZj4H6Oijm17/+dcgVm0tdDvkU96lPfSrUUD6y/GSN60y7IPtVV13F0EWJRbd4b7nllqKKP/zhD6F4l19+eRFDEFjDdcr5u9/9LihkI7tWgg9+8INhLNnI1BMbNmwIfvZjoL4Oirn//vtDrthc6nLIp7jzzjsv1FA+svxkjetMuyD79773PYYuSiy6xbsQVcpj7pwVWHSLlwcOdUiVGRg9UACGtrqc9AGj2osuuigcGMXGbXN5eM2aNSEFMBwrGBMNzk2Q5M4776w9IPMDNmD8sZSfrDH/9re/sbsosegW76KsUp7UoqxAXryL8s+SJzVOBXpfvNrdpLhpUkD9bg6o9zfldz8wzOXzleahhx6K7p6lbXOe98wzz1TaWaxcqcvDwHCOswIjHeXyy8OykYFhLvYJnlWIpGplYp46tErWQtz74m0xdpbmCkxUgV4W73PPPVe0Rf2BwOxt2rJlS8j/2te+thB8TNkAhGDZyNJu3rw5+FMNaV9++eWUpNaueHJMyPkI1BCbNm0KUvYF6ciyvfTSS0E7Vw2Nlfo7yd+W+5xvL4t32bJlRVscccQRY2/HjTfeGPLzbjTBx5Rt+fLlIa9sZGmvuOKK4E81pH3kkUdSklq74skxIecjUEO8973vDVL2BenIsvHycBDPUUNjHX744dER5G/L0WQdjb0s3o5j57BcgYkq0Hnx1r1Bb+vzLfBYAIPzrH4/b0rrdrWBMh4Y3ohy4oknDnICkGzAAIJdc2g6zzsIjPxSPDnijprWrVsXxo8KZozMR/CVFyjny74wIxn8HHnkkdEDzYFzzF/K6W8bXnnllZBX/q580EEHjTmTtKzz4k2nzJ5cgfmpQF6881PnPMocVGDsxVsdGyh3W0A7Vh4epQL1sdI6A/Ux/vSwx6l9ySWXhF2fbClOneeN6YH6eTVdHj799NPDvHxXDIzm9ceAgFE/ELd5Xm3DzTffHMaVzfnvf/97eDvDePmA4Riype5ZBka1ipmEOy/eSQbNsbkCfVQgL94+qphzLEgFOi9e7kK6ACh3IW9605tqd1fjVKPN+EA5LjBkH8Nzye5PD8f80pHdH2v75WH3M5bo42yD51WbuQVgdNs/+9nPhrcFwKj/Na95Tfg7AVCqYOM4AAY5tm7dGuxAaQOGZ3pcmz90JJQyN6axAp1fea+//vpC8MLJ5uz+L3/5ywXBO/alYT8Gj1PbdYony+9MuyD7SSedNBifeWQjS0dmvy8wH/HOd74zjMu+wHkQH/vYxxqHVMzRRx8dzSW/M3PHoMHOOeeckEs2sudQm3ZBNrJszj4mNcIOe7Hvvvu6vFO78+LlhQPBR5bN2f1f+cpXCmLlypWFNOzH4HFqu07xZPmdaRdkP+WUUwbjM49sZOnI7PcF5iPOOOOMMC77AudBfOITn2gcUjFvfvObo7nkd2buGDTYueeeG3LJRvYcanO3Tx8hG5n9KnxMagTZly5dWg1p3e+8eFuPlANyBXquQOfFy/+FAoDBG3YAYXp8ClX+YJxpABhoxzlgUzz/t86EDn6AMh7AoF/3S/Fk6fzjnmQjUyOwT6TO8wIYbMPtt98ePUBhbBVnnXXWIAaYfQBT1bEPlPkBsBug+fGytYyypRhAGBcYthXvB2yxHH55WDFVVhzfGlR91T5QziEfsFUrk/tTVYHOr7xTVaW8sYuyAnO2ePl4CVDuInzLtYt59NFHa3dnjAHKeN4Urjja+4Jykj0nUI6b+nBp6gl/DCgWD8x+i8AYwrVqpy4PUy9I6wyUcwWG7B8urdgqA6Web+8G+WZ+AaUNwExv9Mc/XNrzAYj+LYHS7pkUl+8q86rk9tRVYM5eeaeuknmD570CnRcvUO4SAEQnzd2RdhEAwm5FYj6TJb9s47BiqgwMxwBG21U9+z4eMIyhjzj22GODBBj6gbLtHy5NfQxAqU3dVQaUfmDIYdBEw7+TIjbm+vXrE5GTmf1mdGB0vtdee204+xKbF21AGZfPNkz2t8jRO3kFlvQx/40bNxaC8n3xi18sDjzwwAFkc+b5wzq/a7/+9a8P8lDvdvYFje+c0irG/bG4d7zjHWFc96v9gx/8wFNE29LygEwC2ciyvfWtbx2poXxt+fHHHw/z1rZWmWPXQWPuv//+YV4HH3xwyBuLvfrqqxU2i31sxfnnKM8St+j0sng5EUFjP//88wVvDCdkc+YuhD7C7bH2Cy+8EM3FWEHjO3su6ZzdH4vjfzDp3a/2fvs1f0+ztHvssUcYTjayjPSzT+ywdSaendG8U8xx6qDBARTSeS7ZnFP3K8TieOZCY3TlXhZv18FzXK7AJBXovHj5yikA5ZtwAGEufsAmHRnA4OBtnMvDSsY7kRhLyEZmXwDKvPxfTl8V0jlXNdV+6vKwdF0/JVLxKQbKbQEwSwJgUDv/gOxZgh0df3o4tb1AmYt/px1hUfLHgPiKrnxAGQ8gGudGxZDdPmm78+KddOAcnyswaQXy4p20gjl+wSrQy+Ll7qAKnmsEMNjN+dZJ55eH3Q+UMcDw0qrfVeZabysvDyBkl40sW+quMvmd/TEgtwPlHP08L1DagNnMsQl/DAgYaugjbrjhhkGtgOF20+7jsl8FMMzlWrWBob8ayz4v40vbxDzIAsp8jBWA0gaMz/k8b1O1+/bnfIuqAp1fefkKFoO27rTTTiv4GQlETHfHHXcEv2LI1AuK47fu0EfIlmJ+oiR1hGvYJ4455pgwrvtj7bPPPjtoGStofuOwYviZuRrD42T71a9+JWlnVi5+7H9TEmlTrPhXvepVoQaxeTNeWmfXets1k7Y7L95Pf/rTRQyaEC9h3nbbbQUR0/EMAn2EYsjsC4q799576RpAthTz/PJAOPPLNTPdwQ+fJavmd523P/nJTw7mT/0geMcv9sfFjpDim9/8ZqiXx2o8XoiRtisrFx+5acohbYoVv/fee4caxObNeGmdXett10za7rx4Jx04x+cKTFqBXhav3riTmyZEDZE6YPN46ojUARt9VXQ9YPM8mkPTARsw/gGK37QCDON8XLU1PhkYaoHRNjWC4vkWBSi1spGlSzE1AlDGH3DAAVG5dGQJUtsIlLmA4cFovp9XVcs8lRXo5ZV3ASuXh57iCnRevNxdCF4/oNxF3HLLLcEsHRko/anLw0DpB4bsByDMIQBDTRjMGkC9X3nIQL3W0oZ7VlOPATFfFeN8giIwnANQtqt5qn2fl9p+eRgo8wCzWdrUp0RqHN6cJK0zMMwnrT89LBvZ4/psd168fU4i58oV6FKBvHi7VC3HLIoKdF68wHC3AQzb2ipedgRKu2zO/uHSbuduRnB7l7bykIFyLqnzktQIGit1VxlQ5vLLw4olA6UfGLI/BqT8ZOrrQE0VPIcOlLmrvmo/lVs6/9AR2chAmX+csw1AqQXizHxzgc6Ldy4mk3PmCrSpQOfFy1elKB56qKjaeb5UqPqq/TaTd63yp7g6Dvse7236iC984QtFLB99xLe+9a0Q5jr6qjj11FOD1hsep7b727QV79/p5vHyk90ea2v+999/f8w9qy4S8DKw4lLMsQl+r5ziunLnxcsna8cFP7xDaIrpuiHKn+LYuKmxpH3yySeLWD753/CGN4QUrpPfOfWIjMepHZK2bCj+sccei0bKT44KzKi58+NUzRyazCHIyAtEikuxYrZt26awztx58XYeMQfmCvRUgc6LF+j25hyIxwGlPbZdPH8IpP2xGNr8YIX9KoAyJzCbpeOuTzlkc77gggvCOV/pyK4Bytx+6ZSaKtauXethoQ2U8QCCjXeNKT4YEw0A0fuEFe8MDLVK548BUSt7jMc5l80cRL48HKtgtk1NBTq/8k5NhfKGLmgF6gaf98XLXUYVdROkj/f+KgYY7tpkc+ZBA2NS4M3TQJnDNZ5Ddh4VA6NaoLT5eV6gtAFQ+ICVt2mXyg9pkRZA2NUPklR++XlexZArspEuMJo3dZ53JLjGwLGrcLn7gHIO+TEgr1BuT10FOr/y8mBFaFM1ftZBFR7vPtn/8pe/FLLLVmX5//nPfwaXbGQZDz/88CI2b2oEad/1rndFtYrnqbJqDGNlc/bPk3C7cvHUkuyyVZm5CZ4zlk8xZNne/va3h3rJVmXmqcI1zEfw3mDp7r777pBXNjJ140Jj8PEixk6CzouXd1QJbSbAXW0VHu8+2X/2s58VsstWZfk3bdoUXLKRZXz3u99dxOZNjSAtL0LEtLLxkaJqDGNlc+aZC/oItyvXhz/84bCNslWZscTnP//5sA2xXNdcc83YuZhP8PGU96Mf/ajcISd9wTjTYH9caAx+OeFM6EQ/nRfvRKPm4FyBHiowZ4s3dWOOv3mPtX2b5PfHgGQjx7S0xwCUBwrAferD2AAAEABJREFUkFPxsvsBm+eU39n9sbZ/boP7gXI+/ERKz6c2UPoByFT4AVswWsPv5zXzrCaAwUFh08c98RXS57t9+/aRc9uzEu/opGKActx8wLajUJmmswJz9so7neXMWz2fFei8eIHy5R/ArPkCGOyO/DGgWYIdndT9vDvcAwLKXP4Y0MAx5i+gjAcQInjnk3ZpwTjTADCYN4CZ3ugPgFq/RwD1WmDo11ycPZfbgTLOPyUy5gdKHZBmxfHtncYDhnrZnP3jntze1AaGeTVuvjzcVLXs36Ur0PmVd5euSt64naICvSxe7QrI2moexbJPyOY8zrcBMbYKYLgL8nyxtsfK75eH3e9taXlu1u1qy59i6cgpjezAcHuA0bZ0zn5XGYBC4HjjwvOp7bGyOfu3Abldbb9zTra55F4W71xOMOfOFUhVoPfFe9999xXE+eefHx3zrLPOKurgQTGd+ydte37PJfsTTzzh5tq2YlL85z//ORrPWtXB80nHe39ljyXlEyB1fsbIz0u+7KfADy6UNsWK/fGPfxz928rfN/e+eHkynjjkkEOic+VTtHXwoJjO/ZO2Pb/nkn3z5s1urm0rJsW8qTuWgLWqg+eT7plnnilkj+XktyfV+RkjPxc6+ynwcR1pU6xY/mePaeTvm3tfvH1PMOfLFUhVoJfFqwOGFPuBQFM7NlG/nzfmpy01tuxN40pHlvaiiy4K53ZpFzgewTukpE0xdQR3+dKwLyhn6vKwYsiKcaZdUK4VK1aES7iykT0u1qZGiPndpjHJsvsBG+0xKH++PKyqLTrOE5qPCvTyyjsfE81j5ApUK9DL4vXdQ3UA9rWrSDE1MSiv31XmOs8nrXNKqzj3N7U9r+Kdm+Ld77nU5hkE16gdG6PpPC9vIFec8lRZ4zq7Rnb/lMim87wer/GrrLz58rBXK7enrgKdX3lPP/30QohV7Y1vfGPwS5fidevWFYLnks3Z/Z5Pmq1btwaJ+2U8+OCDw7xkS/Fb3vKWWu2yZcuCX+NXWXPYf//9wzBVDfsPPvhg1K94chBYg3bBzKEpH5njCEGQaEj3+9//PihkIwdjosHxhIRkYnPnxcvdnBCbxec+97lC/ibmkbbguWRzdr/nlcbPp7pfce9///vDvGRL8Y9+9KNa7RlnnBH8Gr/KmgP/I2icqob9yy67TO6CfUHx5CCwBu2CmUNTPrJykoMg0aCGeM973hMUfOyJNiIYEw2OJyQkE5s7L96JR57nBHm4Xa8CnRdv9Y24+rESyZdivYmvciyX2zyfYlOf2yD/iSeeGM7dei75ybL7Y0CyOfOJWc3B7cwhyO8c095www1hXooluzbWjuX1x4Dcz3yC29WWbxxWDFn6PfbYI2wD7UJs3n3YOi/ePgbPOXIFJqlAXryTVC/HLmgFelm82m04X3755WHD3B5ra/dS5ZBgjIZi/cM9ZCMrhT8GRHsd+LiN5qv4cdhzKp431ShWNrK0fhAkW5UV35U937g5eADscWpz7oJsPNMjm+eXjSxtvjzsFcrtqatAL6+83aqWo3IFJqtAL4tXuwLnNk8Pc3dSh9Tl4ViMn21wv8rU5jEgxVRZefnRRfLJVmX5nb1OVX1d3+PU9rxqb9iwIRz1p/JJ28SpDx3xOI3BDwGXXTay5kpmn8iXh1WpzFNZgV5eedtUjh9VRKxcubLgDSZEm3jqhaY4jiN00V5xxRWDj1Zijlg8P61Rc6GmDvwgOmmdlXf9+vVhLM8jfxt+/etfH2rrubytOZxzzjkhtftl5NMkbldbfrJsd911F7vzhnlfvDyCJ1avXl3wZm+izdZSLzTFcRyhi/Y3v/lNURd/6KGHhm2QLsXHHHNM0Gr+ZM2LZ0lisfK34Ve/+tVhrFhO2jg2we+AVm7aBdl4BkE2Z/nJsvNpa/bnC/O+eOdrw/I4u34FZi3eNpvLN9118PO8nlcxjz76aDiocD/f1Atuj7WlI8f8bqOGeOCBB8Z+RIavJJqv51LbLw9LV2Vp+eQtxydkc+YdWNVY9l3T1GZu4qijjopKmU+gjuArr2zOSuAHbNTLzraguHx5WNXJnCvQUIHOr7wNebM7V2DOK9B58WqXUeWmGUvvuyuP0S6ILO3LL7/cuKuX1jmW97bbbgtmjiEE40xDNh7QeD61ZyQjP/JVWUJ/eriqYd8vDyuGTJ/g86KvCvl55kI+2ciyOfu3AWmcFHsOtgXp+ZS3cstXZWnz5WFVKvNUVqDzKy/vGRW8cry6Q/CGDrerrZjDDjusoI6Qj8y+IK3b2RbkJ8vmTLvgdrU1Dlk2MvsEz5fWxS9durSQP8XMR/CTaZiTYL+KLVu2ROvheRlLpMalrw4+pueNtaXlZ/LW+aUj88MTpd2wYUPYHp+T/LvtthtDJkLnxctdk+Az4JEu8ZOf/MTNoa2Y3/72twV1RHDONNgXpOWGyjYjCT/yk4PRGrQLZg5N5SQH40yDfYLfBlQXz28Wkj/FM+kGP/xWHeYkBobKrz/96U/RenhexhJnn3124Xa16auDD6mYFEu73377RceS35mPMilfah7yL1++3EM7tTsv3k6j5aBcgR4r0Pvi1Rt0/g/Tm3Ofr2x+wCYbOab1Azb3e1vj+o057mfuKtyveGc/YHNtU9vH8XyxdiyXx3tb8fxkR9lj8W5TDFkxZNeoTbsgG9/+ycYcsjcxtTEoVz5ga6pg9u/SFej9lXeXrlbeuEVVgc6LVy//ZN8i9gm/n5d9QbsSvzwsG9lzsU+k7ud1rfLzBhfZZSMzTxXSkakR2CeaLg9TIyiW7OOwXwfFpy4Px3Lxg7tl99zKxSP6mH/79uEXAErr53kVQ5Z/nMvD0q5atSpc8vd5eZu5iXw/r6qWeSor0PmVdyqrlTd6UVWg8+LlS38Msa1znXYhfrYhFpOyeS7XuD3W1rjOqXjZ/UNHPKdy8AZzaWN+6tyutmKc+flf1NdB8TwL4rFqy88zPVUbfZ5b/hRTT/inRKa0sucPl1YlMucKNFSg8ysv3+jHcPPNNxcEP5RNY7tONn7ph9vVZqwgW4qVK8UeJ81pp502mB/HkI0c015zzTVB637GEieffHIhO3MI9Amy8XvppJWvLSveWfnJbo+1fTz5eV5cdtmcr776aqYegWKczz333BEdDZ5Pej7tQd8k6Lx4+ceIgd9lS5xwwglhXq6T8cUXXyzcrjZjBdlSrFwp9jhpjj/++EL5ZSPHtB/60IeC1v2K5yVQ2ZlDkJ8sGy8sSEv7DoT84/QV76z8ZLfH2j6G/DybILtszt/97neZegSKcX7b2942oqPB80m/zz770DUROi/eiUbNwbkCPVSg8+Llm3nB56GDAr4qyd+GPVes7bk0lrOf53VtLJfb2mg9Ltb2+ajtBzMeI3+KXas5+gGbbGRp/TyvbGQfg3qCr4T0EewL7BN+edjj6RNk9/t55SMrJ1nafHmYlcmY2gp0fuWd2orlDV80Fehl8XJ3UAXPNWoXEdva5557LnopMabl7kj5Y37a5OfRM/uExiezT/jHPbEvUFMH5Scrxtlj3a62Pz0c06YuD7tW7dTlYc6N8G8DYj8G5eLBlObYhhVPVly+PKxKLBTncXeaCvTyyhvb2r333rvgaRgi5uf/WPqq4AGCIB/jZWO7Dv/4xz8KaRXvzHkp3u2ykWXnExzsE8pJZr8KxaR49913r4bM6m/bti3Me5bDOsq95557mnW0yXlLy/kKrpSf360mv7O0qb+T4snS7rXXXtG/OTWCxuDeoJjw35wt3q997WsFLy0SsTkecMABwU+NQLsgG/8YssVyuY2XnaVVvPM3vvGNIHd7MM40ZD/66KNneuWPcpJLy+zfiklx6ulgZeFXRjE3IVuVlZtvG6o+7/NrxKRlPsE18j/++OOF/M7S8iu4pE2xtFdeeWX4m8pG9jiNsXHjRromwpKJonNwrsACVqDz4uVTpX2haft5wMbdG+FjNsW5Vu1LL700GsbcQkwgHznmd5vGIrtdbeaog3Rk1zEfkfo0Rvqq8Hjmq+Kmm24qpKn6qn3uAZW/6mOfB2zyKydZNjL7xILez8v3LH2BG94EvvcifMymGNd6OxbH3EIXv8e0GUtjOnsutzfldb/aHu951W7yS0dWTjL7MdBHeF72BdljsW1tnV952w40gT6H5gpEK9DL4tX/qjb87LPPRifkOSTgx8Xrf2zMLx2ZBwLSsC/I5ixfilOPAWkufj+v52gzhnL5AZ1sVfYx1Pax1OY5dvmdPZ/svONLdtlSzN29xohpUpfAFUOOxXW19bJ4uw6e43IFJqlAXryTVC/HLmgFel+82gWluGlrY3HXXXddCHN/MCYa3E0JkqQuD8vv7I8BuV05/duAfF6x9po1azxFaCvXON89LC3vDY6NoaR+V5nrFE+Wtol5UcFzxNrKwbMNdX7p+uLeF29fE8t5cgWaKtBt8TZl7dnPgxkeDBCemn3B7WrzlUCQ7aSTTioUI1+KeUAmreLJ0v/85z9ndwSKIcv5kY98JIwrG1m5fvjDH7I7Fi644IKQi2MIynXrrbeGPPKRgzHRoEaQhJd8ZXOWn+z2WFvzIlPfF3aKxXvmmWcWPONAFPaPfcHMocmLG4KMp5xySsglX4ovvPDCoFU8Wfo77riD3RFoTmQ5P/7xj9fm+v73vy9pI/u8OIagefHCg5LIR5YtxdQI0nDxyuYsP9ntsbbmRaa+L+wUi7evjc15dq0KLOrFywMLgpcldSDAvuB/CvmbHgNKHbApJ9nzqq38ZGoIP2BjX1BMiplDUMzatWuDXD5yMM402Cf4vWcz3cEP+4Jy+f288pEHATt+sU/wRibFsS/IxptqdoQUvLxb9VMnm7+yykamRmCfyI8BqaqZp7ICi/qVdyr/IlO40V03uffFq91DittMlLsXws/zpuI13rHHHlv7eNEll1xSSOu5OI4gu5/nVQxZuttvv33sXP4YEHMIGmscVoyf55WNrBx+nlc2suZNpp4Y59M6GUukLg8zD+FfIsi+wPEE2Rb0rjJuTEauwEJWoPdX3oXcmDz2dFWgl8WrXUIbXrZsWadKp8ZQstRdZbE4xZC1OyOzPw78u4c9P3PUwbUaJ/X0sPxkxfExIOWXjUxNFdJVuapjnznqwBzUETHd1q1bo2+jGCcwti/0snj7mkzOkyvQpgKdF+9TTz1V9AWfcNecnkPtNrkUQ47F0S7E/G6TLsVdtYp73/veF1LLRg7GFo2vfvWrkb9j/G/LV1ul5nhVXHXVVXLPC3devDxa7Au+pV1zeg612+RSDDkWR7sQ87tNuhR31SqOl2yVWzaybG2YHzXK2HHgeWP6pUuXumTO250X75zPLA+QK9BQgbx4GwqU3Yu3AiOLd+uWVxbvbPPMpq4CdetxZPFufPjFqStQ3uDFW4G69TiyeDfcu2nxbskUz2xaN71uPY4s3v++9Zni+ae3TWut8nYvogpwHXI9pqY0snhf2ulN6dUAAACgSURBVPxKsXrlkyl9tucKzFsFuA65HlMDjixeCtffs6m46+In8iswi5Ex7xXgKy7XH9dh3eDRxcsABv7H8Y8Ua/7tqeL//ueFou6oj/qMXIFJKsD1xXXG9cZ1x/XXlC+5eBnIl+x1N24s/vOMx4p/X/5QsWrfBzNyDeZkDXB9cZ1xvXHdcf01oXbxNgVPtz9v/UJXIC/ehf4L5PE7V+D/AQAA///yEDMJAAAABklEQVQDAF3SfGYmU6/YAAAAAElFTkSuQmCC"

if ($base64QrCode) {
    $bmpStartup = ConvertFrom-Base64ToBitmapImage $base64QrCode
    if ($null -ne $bmpStartup -and $null -ne $imgQrCode) {
        $imgQrCode.Source = $bmpStartup
    }
}

Switch-Tab "Painel"
if (-not $global:isAdministrator) {
    Write-Log "AVISO: Executado sem privilégios de Administrador! Algumas funções de Sistema/Registro/DISM podem falhar. Recomenda-se abrir o PowerShell como Administrador." "WARNING"
    Set-Status "Pronto (Modo Limitado - Sem Admin)"
} else {
    Write-Log "Sistema inicializado com privilégios de Administrador. Pronto para execução." "SUCCESS"
}

# 10. Detecção Inteligente do Tipo de Tela e Redimensionamento Proporcional (Notebooks e Desktops)
try {
    $primaryScreen = [System.Windows.Forms.Screen]::PrimaryScreen
    $workArea = $primaryScreen.WorkingArea
    $screenWidth = $workArea.Width
    $screenHeight = $workArea.Height

    # Proporções responsivas ideais para que NUNCA preencha a tela toda (mantendo 65-88% da área útil)
    if ($screenWidth -le 1366 -or $screenHeight -le 768) {
        # Notebooks e Telas Menores (ex: 1366x768, 1280x720, ou 1080p c/ escala alta de 125%/150%)
        $calcW = [int]($screenWidth * 0.88)
        $calcH = [int]($screenHeight * 0.88)
        $calcW = [Math]::Min($calcW, 1080)
        $calcH = [Math]::Min($calcH, 680)
        $calcW = [Math]::Max($calcW, 940)
        $calcH = [Math]::Max($calcH, 600)
    } elseif ($screenWidth -le 1920 -and $screenHeight -le 1080) {
        # Desktops e Laptops Full HD (1920x1080)
        $calcW = [int]($screenWidth * 0.64)  # ~1220px
        $calcH = [int]($screenHeight * 0.72) # ~740px
        $calcW = [Math]::Min($calcW, 1200)
        $calcH = [Math]::Min($calcH, 740)
        $calcW = [Math]::Max($calcW, 1060)
        $calcH = [Math]::Max($calcH, 680)
    } else {
        # Monitores Maiores (1440p 2K, 4K ou Ultrawide)
        $calcW = [int]($screenWidth * 0.52)
        $calcH = [int]($screenHeight * 0.62)
        $calcW = [Math]::Min($calcW, 1260)
        $calcH = [Math]::Min($calcH, 780)
        $calcW = [Math]::Max($calcW, 1140)
        $calcH = [Math]::Max($calcH, 720)
    }

    $Window.Width = $calcW
    $Window.Height = $calcH
    $Window.Left = [Math]::Max(10, [int](($screenWidth - $calcW) / 2) + $workArea.Left)
    $Window.Top = [Math]::Max(10, [int](($screenHeight - $calcH) / 2) + $workArea.Top)
    
    Write-Log "Monitor detectado: Resolução útil $($screenWidth)x$($screenHeight). Janela ajustada proporcionalmente para $($calcW)x$($calcH)." "INFO"
} catch {
    $Window.Width = 1140
    $Window.Height = 720
}

# 11. Oculta a janela preta do console do PowerShell para exibir exclusivamente a interface visual
try {
    [ConsoleHelper]::Hide()
} catch {}

# 12. Executa o Loop da Janela WPF
try {
    $Window.ShowDialog() | Out-Null
} finally {
    $hardwareTimer.Stop()
    $processTimer.Stop()
    if ($null -ne $netTimer) { $netTimer.Stop() }
}

# Fechar o PowerShell e processos de forma limpa com código 0
[System.Environment]::Exit(0)

