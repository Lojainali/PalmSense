/// Why weather could not be shown (location string is empty or missing).
enum LocationIssue { noLocation }

class LocationUnavailable implements Exception {
  final LocationIssue issue;
  const LocationUnavailable(this.issue);

  @override
  String toString() => 'Location unavailable: ${issue.name}';
}
