//
//  DeclGroupSyntax+Members.swift
//
//  Created by Waqar Malik on 11/6/26.
//

import SwiftSyntax

extension DeclGroupSyntax {
  /// The access modifier for a member added by a macro: `public` when the type is `public` or
  /// `open`, `package` when the type is `package`, otherwise empty.
  var memberAccessModifier: String {
    for modifier in modifiers {
      switch modifier.name.tokenKind {
      case .keyword(.public), .keyword(.open):
        return "public "
      case .keyword(.package):
        return "package "
      default:
        continue
      }
    }
    return ""
  }

  /// The instance variable member named `name`, if the declaration has one.
  func declaredVariable(named name: String) -> DeclaredVariable? {
    for item in memberBlock.members {
      if let declared = item.declaredVariable(named: name) {
        return declared
      }
    }
    return nil
  }
}

/// A variable declared by a member of a type.
struct DeclaredVariable {
  /// The member that declares the variable.
  let item: MemberBlockItemSyntax
  /// The variable's name.
  let pattern: IdentifierPatternSyntax
  /// Whether the member declares no other variables, as `let a = 1, b = 2` does.
  let isOnlyBinding: Bool
}

extension MemberBlockItemSyntax {
  /// The instance variable named `name`, if the member declares it. Static and class members are
  /// ignored because they do not conflict with an instance member.
  func declaredVariable(named name: String) -> DeclaredVariable? {
    guard let variable = decl.as(VariableDeclSyntax.self), !variable.isTypeLevel else {
      return nil
    }
    for binding in variable.bindings {
      if let pattern = binding.pattern.as(IdentifierPatternSyntax.self), pattern.identifier.text == name {
        return DeclaredVariable(item: self, pattern: pattern, isOnlyBinding: variable.bindings.count == 1)
      }
    }
    return nil
  }
}

extension VariableDeclSyntax {
  /// Whether the variable is declared `static` or `class`.
  var isTypeLevel: Bool {
    modifiers.contains { $0.name.tokenKind == .keyword(.static) || $0.name.tokenKind == .keyword(.class) }
  }
}
