@{
    RootModule = 'ELECTRO.Development.psm1'
    ModuleVersion = '0.0.1'
    GUID = '986d485e-3a6d-4fe3-b27b-df9d5bdaea24'
    Author = 'ELECTRO'
    CompanyName = 'The ELECTRIS Project'
    Copyright = 'MIT License'
    Description = "ELECTRO's development tools"
    PowerShellVersion = '7.0'
    PowerShellHostVersion = '5.1'
    RequiredModules = @('ELECTRO.Core')
    FunctionsToExport = @('Sync-Mods', 'Update-Feishin', 'Start-TWAOS', 'Start-RustyPaint', 'Start-Prismora', 'Start-ELTS', 'Start-Dotfiles')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
