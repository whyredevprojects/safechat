class IncomingCall {
  final String roomId;
  final String from;
  final int ts;

  IncomingCall({required this.roomId, required this.from, required this.ts});
}

class Contact {
  final String matrixUserId;
  final String phone;
  final String? displayName;

  Contact({required this.matrixUserId, required this.phone, this.displayName});

  Map<String, dynamic> toJson() =>
      {'matrixUserId': matrixUserId, 'phone': phone, 'displayName': displayName};

  factory Contact.fromJson(Map<String, dynamic> j) => Contact(
        matrixUserId: j['matrixUserId'] as String,
        phone: j['phone'] as String,
        displayName: j['displayName'] as String?,
      );
}
