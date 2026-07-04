import 'package:flutter/material.dart';

enum SimStatus { idle, patrolling, detected, error }

class StatusPill extends StatelessWidget {
  final SimStatus status;
  const StatusPill({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final config = switch (status) {
      SimStatus.idle => (Colors.grey, 'Idle'),
      SimStatus.patrolling => (Colors.blue, 'Patrolling'),
      SimStatus.detected => (Colors.green, 'Detected'),
      SimStatus.error => (Colors.red, 'Error'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: config.$1.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: config.$1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: config.$1, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(config.$2, style: TextStyle(color: config.$1, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}