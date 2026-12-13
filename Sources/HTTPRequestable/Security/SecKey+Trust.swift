//
//  SecKey+Trust.swift
//
//  Created by Waqar Malik on 9/6/25.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if canImport(Security)
@preconcurrency import Security

@available(*, deprecated, message: "Pin public keys with HTTPPublicKeyPin hashes in an HTTPPinningPolicy instead of bundling certificates")
public extension SecKey {
  /// Retrieves the raw data representation of the key.
  ///
  /// - Returns: A `Data` object containing the raw key data, or `nil` if the key data cannot be extracted.
  ///
  /// This property uses `SecKeyCopyExternalRepresentation` to obtain the external representation
  /// of the key. Note that not all keys support external representation, and this method may return `nil`
  /// for such keys.
  var data: Data? {
    SecKeyCopyExternalRepresentation(self, nil) as? Data
  }
}

#endif
