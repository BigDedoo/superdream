// Members of URLSession that only Apple's Foundation has. Windows reports no "expensive" or "constrained" networks
// through libcurl, so the two properties are accepted without effect. They matter for the iOS app's automatic updates.
import Foundation
import FoundationNetworking

extension URLRequest {
  var allowsExpensiveNetworkAccess: Bool { get { true } set {} }
  var allowsConstrainedNetworkAccess: Bool { get { true } set {} }
}

extension URLSessionConfiguration {
  var allowsExpensiveNetworkAccess: Bool { get { true } set {} }
  var allowsConstrainedNetworkAccess: Bool { get { true } set {} }
}

/// libcurl verifies the server itself (Schannel, the system's certificate store) and never raises this challenge.
let NSURLAuthenticationMethodServerTrust = "NSURLAuthenticationMethodServerTrust"
