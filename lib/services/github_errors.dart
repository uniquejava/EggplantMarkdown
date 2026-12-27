/// The workspace closed or its credentials changed during a request.
class GitHubRequestCancelled implements Exception {
  const GitHubRequestCancelled();
}

sealed class GitHubException implements Exception {
  const GitHubException();
}

class GitHubAuthRequired extends GitHubException {
  const GitHubAuthRequired();
}

class GitHubTokenInvalid extends GitHubException {
  const GitHubTokenInvalid();
}

class GitHubNotFound extends GitHubException {
  const GitHubNotFound();
}

class GitHubPathNotFound extends GitHubException {
  const GitHubPathNotFound({this.truncated = false});
  final bool truncated;
}

class GitHubRateLimited extends GitHubException {
  const GitHubRateLimited([this.reset]);
  final DateTime? reset;
}

class GitHubNetworkError extends GitHubException {
  const GitHubNetworkError();
}

class GitHubUrlError extends GitHubException {
  const GitHubUrlError();
}
