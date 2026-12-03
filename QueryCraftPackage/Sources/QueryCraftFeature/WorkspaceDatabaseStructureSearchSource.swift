import Foundation

struct WorkspaceDatabaseStructureSearchSource: WorkspaceGridSearchDataSource {
    let revision = UUID()
    let items: [WorkspaceDatabaseSchemaEditorState.ColumnItem]
    let fields: [WorkspaceDatabaseSchemaGridField]
    let primaryKeyColumnIDs: Set<UUID>
    let automaticValueStyle: WorkspaceDatabaseSchemaEditingDescriptor.AutomaticValueStyle?

    var columns: [WorkspaceDatabaseDataColumn] {
        fields.enumerated().map { index, field in
            WorkspaceDatabaseDataColumn(id: index, name: field.title)
        }
    }

    var rowCount: Int { items.count }

    func row(at index: Int) -> WorkspaceDatabaseDataRow? {
        guard items.indices.contains(index) else { return nil }
        let item = items[index]
        let isPrimaryKey = primaryKeyColumnIDs.contains(item.id)
        let values = fields.compactMap(\.columnField).map { field in
            WorkspaceDatabaseDataCell.text(item.definition.gridValue(
                for: field,
                isPrimaryKey: isPrimaryKey,
                automaticValueStyle: automaticValueStyle
            ))
        }
        return WorkspaceDatabaseDataRow(id: index, values: values)
    }
}

extension WorkspaceDatabaseSchemaEditorState.ColumnDefinition {
    func gridValue(
        for field: WorkspaceDatabaseSchemaEditingDescriptor.ColumnField,
        isPrimaryKey: Bool,
        automaticValueStyle: WorkspaceDatabaseSchemaEditingDescriptor.AutomaticValueStyle?
    ) -> String {
        switch field {
        case .name:
            name
        case .type:
            type
        case .characterSet:
            supportsCharacterSetAndCollation
                ? (characterSet.isEmpty ? "default" : characterSet)
                : ""
        case .collation:
            supportsCharacterSetAndCollation
                ? (collation.isEmpty ? "default" : collation)
                : ""
        case .primaryKey:
            isPrimaryKey ? "1" : "0"
        case .nullable:
            isNullable ? "1" : "0"
        case .defaultValue:
            if isGenerated {
                "EMPTY"
            } else {
                switch defaultMode {
                case .none: "EMPTY"
                case .null: "NULL"
                case .value, .expression:
                    defaultValue.isEmpty ? "''" : defaultValue
                }
            }
        case .automaticValue:
            if automaticValueStyle == .identity {
                isAutoIncrement ? "1" : "0"
            } else {
                extraDisplayValue.isEmpty ? "NONE" : extraDisplayValue
            }
        case .generatedStorage:
            isGenerated ? generatedStorage.rawValue : ""
        case .generationExpression:
            generationExpression
        case .comment:
            comment
        }
    }
}
