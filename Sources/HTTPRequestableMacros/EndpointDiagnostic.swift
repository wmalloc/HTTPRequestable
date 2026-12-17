//
//  EndpointDiagnostic.swift
//
//  Created by Waqar Malik on 12/16/26.
//

import SwiftDiagnostics
import SwiftSyntax

/// The errors reported by `@Endpoint`.
enum EndpointDiagnostic: DiagnosticMessage {
  /// The macro is attached to something other than a struct or class.
  case unsupportedDeclaration
  /// The type already declares the named member, which the macro adds.
  case memberAlreadyDeclared(String)

  var message: String {
    switch self {
    case .unsupportedDeclaration:
      "@Endpoint can only be applied to a struct or class"
    case .memberAlreadyDeclared(let name):
      "@Endpoint cannot be used on a type that already declares '\(name)'"
    }
  }

  var diagnosticID: MessageID {
    switch self {
    case .unsupportedDeclaration:
      MessageID(domain: "HTTPRequestableMacros", id: "Endpoint.unsupportedDeclaration")
    case .memberAlreadyDeclared:
      MessageID(domain: "HTTPRequestableMacros", id: "Endpoint.memberAlreadyDeclared")
    }
  }

  var severity: DiagnosticSeverity {
    .error
  }

  /// An error at the name of a declared variable that conflicts with a member the macro adds.
  ///
  /// Offers to remove the declaration, unless it also declares other variables.
  static func conflict(with declared: DeclaredVariable) -> Diagnostic {
    let name = declared.pattern.identifier.text
    let item = declared.item
    let fixIts = declared.isOnlyBinding
      ? [FixIt(message: RemoveMemberFixIt(name: name),
               changes: [.replaceText(range: item.position ..< item.endPosition, with: "", in: Syntax(item))])]
      : []
    return Diagnostic(node: declared.pattern, message: EndpointDiagnostic.memberAlreadyDeclared(name), fixIts: fixIts)
  }
}

/// Offers to remove a declaration that conflicts with a member added by `@Endpoint`.
struct RemoveMemberFixIt: FixItMessage {
  let name: String

  var message: String {
    "Remove '\(name)'"
  }

  var fixItID: MessageID {
    MessageID(domain: "HTTPRequestableMacros", id: "Endpoint.removeMember")
  }
}
