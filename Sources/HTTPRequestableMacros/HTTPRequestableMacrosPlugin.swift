//
//  HTTPRequestableMacrosPlugin.swift
//
//  Created by Waqar Malik on 11/6/26.
//

import SwiftCompilerPlugin
import SwiftSyntaxMacros

/// Compiler plugin exposing the HTTPRequestable macros.
@main
struct HTTPRequestableMacrosPlugin: CompilerPlugin {
  let providingMacros: [any Macro.Type] = [
    EndpointMacro.self,
    URLMacro.self,
    HTTPFieldNameMacro.self
  ]
}
