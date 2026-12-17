//
//  EndpointMacro.swift
//
//  Created by Waqar Malik on 11/6/26.
//

import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

/// Implementation of the `@Endpoint` macro.
/// Always adds stored `headerFields`, initialized from `headerFields:` when given. Adds `method`
/// (first unlabeled argument), `path` (`path:`) and stored `queryItems` (`queryItems:`) only when
/// those arguments are passed, so hand-written members can be combined with the macro. Members are
/// `public` when the type is `public` or `open`, and `package` when the type is `package`.
///
/// Every declared variable that conflicts with an added member is reported, each at its own name.
public struct EndpointMacro: MemberMacro {
  public static func expansion(of node: AttributeSyntax,
                               providingMembersOf declaration: some DeclGroupSyntax,
                               conformingTo protocols: [TypeSyntax],
                               in context: some MacroExpansionContext) throws -> [DeclSyntax] {
    let arguments = node.arguments?.as(LabeledExprListSyntax.self) ?? []
    let method = arguments.first { $0.label == nil }?.expression
    let path = argument("path", in: arguments)
    let headerFields = argument("headerFields", in: arguments)
    let queryItems = argument("queryItems", in: arguments)

    guard declaration.is(StructDeclSyntax.self) || declaration.is(ClassDeclSyntax.self) else {
      throw DiagnosticsError(diagnostics: [Diagnostic(node: node, message: EndpointDiagnostic.unsupportedDeclaration)])
    }

    // Members added only when their argument is passed conflict only then.
    var addedNames = ["headerFields"]
    if method != nil { addedNames.append("method") }
    if path != nil { addedNames.append("path") }
    if queryItems != nil { addedNames.append("queryItems") }
    let conflicts = addedNames.compactMap { declaration.declaredVariable(named: $0) }
    guard conflicts.isEmpty else {
      throw DiagnosticsError(diagnostics: conflicts.map { EndpointDiagnostic.conflict(with: $0) })
    }

    let access = declaration.memberAccessModifier
    var members = [EndpointMember.headerFields(headerFields, access: access)]
    if let method {
      members.append(EndpointMember.method(method, access: access))
    }
    if let path {
      members.append(EndpointMember.path(path, access: access))
    }
    if queryItems != nil || declaration.declaredVariable(named: "queryItems") == nil {
      members.append(EndpointMember.queryItems(queryItems, access: access))
    }
    return members
  }

  /// The expression passed for the labeled argument, if any.
  private static func argument(_ label: String, in arguments: LabeledExprListSyntax) -> ExprSyntax? {
    arguments.first { $0.label?.text == label }?.expression
  }
}
