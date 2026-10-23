@{
    RootModule = 'ELECTRO.System.Maintenance.psm1'
    ModuleVersion = '0.0.1'
    GUID = 'e9adddff-9a28-4f38-b242-1ac6359801a1'
    Author = 'ELECTRO'
    CompanyName = 'The ELECTRIS Project'
    Copyright = 'MIT License'
    Description = 'ELECTRO''s tools for system maintenance'
    PowerShellVersion = '7.0'
    PowerShellHostVersion = '5.1'
    RequiredModules = @('ELECTRO.Core', 'ELECTRO.System')
    FunctionsToExport = @('Update-SystemDaily', 'Update-SystemWeekly', 'Start-PodmanContainerUpdate', 'Update-ElectricAUR', 'Update-Flatpak', 'Update-DKMS', 'Update-System', 'Upgrade-System')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()

}

