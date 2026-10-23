@{
    RootModule = 'ELECTRO.Agentic.psm1'
    ModuleVersion = '0.0.1'
    GUID = 'f068faf7-982c-4c72-b33a-fbe92b25f85c'
    Author = 'ELECTRO'
    CompanyName = 'The ELECTRIS Project'
    Copyright = 'MIT License'
    Description = "ELECTRO's tools for an Agentic environment"
    PowerShellVersion = '7.0'
    PowerShellHostVersion = '5.1'
    RequiredModules = @('ELECTRO.Core')
    FunctionsToExport = @('Start-OpenCode', 'Start-Claude', 'Start-Codex', 'Start-Gemini', 'Start-Grok')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}

