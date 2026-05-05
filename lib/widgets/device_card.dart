import 'package:flutter/material.dart';

class DeviceCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final bool isOn;
  final VoidCallback onToggle;
  final String status;

  const DeviceCard({
    super.key,
    required this.title,
    required this.icon,
    required this.isOn,
    required this.onToggle,
    this.status = '',
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        color: isOn ? Colors.black : Colors.white,
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(32),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(
                      icon,
                      color: isOn ? Colors.white : Colors.black,
                      size: 28,
                    ),
                    Transform.scale(
                      scale: 0.8,
                      child: Switch(
                        value: isOn,
                        onChanged: (_) => onToggle(),
                        activeThumbColor: Colors.white,
                        activeTrackColor: Colors.grey[800],
                        inactiveThumbColor: Colors.grey[400],
                        inactiveTrackColor: Colors.grey[200],
                      ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: isOn ? Colors.white : Colors.black,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      status.isNotEmpty ? status : (isOn ? 'On' : 'Off'),
                      style: TextStyle(
                        color: isOn ? Colors.white70 : Colors.black38,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
