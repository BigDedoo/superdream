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

/// A session delegate that passes everything on to the delegate of the task. Apple's URLSession does this by itself.
final class TaskDelegates: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  private func owner(_ task: URLSessionTask) -> URLSessionDataDelegate? { task.delegate as? URLSessionDataDelegate }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    guard let owner = owner(task) else { return completionHandler(.performDefaultHandling, nil) }
    owner.urlSession(session, task: task, didReceive: challenge, completionHandler: completionHandler)
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    guard let owner = owner(task) else { return completionHandler(nil) }
    owner.urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: request, completionHandler: completionHandler)
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    guard let owner = owner(dataTask) else { return completionHandler(.cancel) }
    owner.urlSession(session, dataTask: dataTask, didReceive: response, completionHandler: completionHandler)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    owner(dataTask)?.urlSession(session, dataTask: dataTask, didReceive: data)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    owner(task)?.urlSession(session, task: task, didCompleteWithError: error)
  }
}
