import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

void main() => runApp(const ControllerApp());

class ControllerApp extends StatelessWidget {
  const ControllerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PS4 Controller UI',
      theme: ThemeData.dark(),
      home: const ControllerPage(),
    );
  }
}

class ControllerPage extends StatefulWidget {
  const ControllerPage({super.key});

  @override
  State<ControllerPage> createState() => _ControllerPageState();
}

class _ControllerPageState extends State<ControllerPage> {
  Offset leftJoystick = Offset.zero;

  BluetoothDevice? esp32;
  BluetoothCharacteristic? commandChar;

  @override
  void initState() {
    super.initState();
    connectToESP32();
    listenToControllerInput();
  }

  Future<void> connectToESP32() async {
    await Permission.bluetoothScan.request();
    await Permission.bluetoothConnect.request();
    await Permission.location.request();

    if (await Permission.bluetoothScan.isGranted &&
        await Permission.bluetoothConnect.isGranted &&
        await Permission.location.isGranted) {
      print("📍 All BLE permissions granted");

      FlutterBluePlus.scanResults.listen((results) async {
        for (ScanResult r in results) {
          print("🔍 Found device: ${r.device.name} (${r.device.id})");
          print("  ↪ Advertised UUIDs: ${r.advertisementData.serviceUuids}");

          if (r.device.name == "ESP32" ||
              r.advertisementData.serviceUuids.contains(
                "12345678-1234-1234-1234-123456789abc",
              )) {
            print("📡 Connecting to ${r.device.name} (${r.device.id})");
            await FlutterBluePlus.stopScan();
            esp32 = r.device;

            try {
              await esp32!.connect();
              print("✅ Connected to ESP32");

              List<BluetoothService> services = await esp32!.discoverServices();
              for (var service in services) {
                if (service.uuid.toString().toLowerCase() ==
                    "12345678-1234-1234-1234-123456789abc") {
                  print("🔧 Found custom service: ${service.uuid}");
                  for (var char in service.characteristics) {
                    if (char.uuid.toString().toLowerCase() ==
                        "12345678-1234-1234-1234-123456789def") {
                      commandChar = char;
                      print("✅ BLE characteristic ready: ${char.uuid}");
                      return;
                    }
                  }
                  print("⚠️ Custom characteristic not found in service");
                }
              }

              print("⚠️ No matching service/characteristic found");
            } catch (e) {
              print("❌ Connection failed: $e");
            }
          }
        }
      });

      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 15));
      print("🔍 Scanning for ESP32...");
    } else {
      print("❌ Missing BLE permissions");
    }
  }

  void sendCommand(String cmd) async {
    if (commandChar != null) {
      await commandChar!.write(cmd.codeUnits, withoutResponse: true);
      print("📡 Sent: $cmd");
    } else {
      print("⚠️ BLE not ready: $cmd");
    }
  }

  void listenToControllerInput() {
    const MethodChannel _channel = MethodChannel('controller_input');

    _channel.setMethodCallHandler((call) async {
      if (call.method == "onButtonPressed") {
        String button = call.arguments;
        sendCommand(button);
      } else if (call.method == "onJoystickMoved") {
        Map<String, dynamic> data = Map<String, dynamic>.from(call.arguments);
        sendCommand("L3:${data["L3"]}");
      }
    });
  }

  Widget buildButton(String label, String command) {
    return ElevatedButton(
      onPressed: () => sendCommand(command),
      style: ElevatedButton.styleFrom(
        shape: const CircleBorder(),
        padding: const EdgeInsets.all(18),
        backgroundColor: Colors.blueGrey,
      ),
      child: Text(label, style: const TextStyle(fontSize: 18)),
    );
  }

  Widget buildJoystick(String label, Offset offset, Function(Offset) onMove) {
    return Column(
      children: [
        GestureDetector(
          onPanUpdate: (details) {
            Offset newOffset = Offset(
              ((details.localPosition.dx - 50) / 50 * 50).clamp(-50, 50),
              ((details.localPosition.dy - 50) / 50 * 50).clamp(-50, 50),
            );

            if ((newOffset - offset).distance > 5) {
              onMove(newOffset);

              int dx = (newOffset.dx / 5).round() * 5;
              int dy = (newOffset.dy / 5).round() * 5;

              if (label == "L3") {
                sendCommand("L3:$dx,$dy");
              }
            }
          },
          onPanEnd: (_) {
            if (offset != Offset.zero) {
              onMove(Offset.zero);
              if (label == "L3") {
                sendCommand("L3:0,0");
              }
            }
          },
          child: Container(
            width: 100,
            height: 100,
            decoration: BoxDecoration(
              color: Colors.grey[800],
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(label, style: const TextStyle(fontSize: 16)),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          "X:${offset.dx.toInt()} Y:${offset.dy.toInt()}",
          style: const TextStyle(fontSize: 14),
        ),
      ],
    );
  }

  Widget buildDPad() {
    return Column(
      children: [
        buildButton("↑", "D_UP"),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            buildButton("←", "D_LEFT"),
            const SizedBox(width: 10),
            buildButton("→", "D_RIGHT"),
          ],
        ),
        buildButton("↓", "D_DOWN"),
      ],
    );
  }

  Widget buildPSButtons() {
    return Column(
      children: [
        Row(
          children: [buildButton("△", "TRIANGLE"), buildButton("○", "CIRCLE")],
        ),
        Row(children: [buildButton("×", "CROSS"), buildButton("□", "SQUARE")]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                buildDPad(),
                const SizedBox(height: 20),
                buildJoystick("L3", leftJoystick, (offset) {
                  setState(() => leftJoystick = offset);
                }),
              ],
            ),
            const SizedBox(width: 40),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [buildPSButtons()],
            ),
          ],
        ),
      ),
    );
  }
}
