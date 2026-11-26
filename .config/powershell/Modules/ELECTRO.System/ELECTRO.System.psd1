@{
    RootModule = 'ELECTRO.System.psm1'
    ModuleVersion = '0.0.1'
    GUID = '181b8f41-bd7c-4f4f-87ee-c7a7ba7294db'
    Author = 'ELECTRO'
    CompanyName = 'The ELECTRIS Project'
    Copyright = 'MIT License'
    Description = "ELECTRO's tools for system management"
    PowerShellVersion = '7.0'
    PowerShellHostVersion = '5.1'
    RequiredModules = @('ELECTRO.Core')
    FunctionsToExport = @('Attempt-ElevateLastCommand', 'Show-Clients', 'Show-Monitors', 'Show-Devices', 'Start-macOS', 'Mount-macOS', 'Mount-Windows', 'Clear-CustOTALogs', 'wineprefix', 'Test-PodmanComposeProject', 'Invoke-PodmanProjectsCommand', 'Invoke-PodmanProjects', 'Update-EFIstub', 'Update-AUR', 'Update-AURgitPackage', 'Update-ElectricAUR', 'Update-Flatpak', 'Update-DKMS', 'Update-System', 'Upgrade-System')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
