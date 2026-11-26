@{
    RootModule = 'ELECTRO.Tools.psm1'
    ModuleVersion = '0.0.1'
    GUID = '1a588c16-365f-4692-ade8-3a9d68041051'
    Author = 'ELECTRO'
    CompanyName = 'The ELECTRIS Project'
    Copyright = 'MIT License'
    Description = "ELECTRO's general helper tools"
    PowerShellVersion = '7.0'
    PowerShellHostVersion = '5.1'
    RequiredModules = @('ELECTRO.Core')
    FunctionsToExport = @('Edit-Profile', 'Edit-Hyprland', 'Edit-DCLI', 'Edit-WayBar', 'Edit-Logs', 'Open-Directory', 'Start-SteamDepotBuild', 'Install-Icon', 'Start-Vencord', 'Install-ADB', 'Start-MillenniumMigrate')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
