import 'dart:convert';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const ForensicDashboardApp());
}

class ForensicDashboardApp extends StatelessWidget {
  const ForensicDashboardApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Dashboard Klasifikasi Bencana Alam',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepOrange),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

// History entry model for scan logging
class ScanHistoryEntry {
  final String id;
  final DateTime timestamp;
  final String filename;
  final String status;
  final double confidence;
  final String? reason;

  ScanHistoryEntry({
    required this.id,
    required this.timestamp,
    required this.filename,
    required this.status,
    required this.confidence,
    this.reason,
  });

  factory ScanHistoryEntry.fromResult(ForensicResult result, String filename) {
    return ScanHistoryEntry(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      timestamp: DateTime.now(),
      filename: filename,
      status: result.disasterType,
      confidence: result.confidence,
      reason: result.reason,
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  static const _maxScanFileSize = 20 * 1024 * 1024; // 20 MB

  late TabController _tabController;
  PlatformFile? _pickedFile;
  String? _sampleUrl;
  bool _isScanning = false;
  bool _hasResult = false;
  ForensicResult? _result;
  String? _errorMessage;
  late final List<ScanHistoryEntry> _scanHistory;

  static const _backendUrl = 'http://127.0.0.1:8000/predict';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _scanHistory = [];
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  final List<SampleItem> _samples = const [
    SampleItem(
      title: 'Cyclone',
      subtitle: 'Contoh citra badai siklon dengan awan putar.',
      icon: Icons.cloud_circle,
      imageUrl: 'https://picsum.photos/seed/cyclone/800/500',
    ),
    SampleItem(
      title: 'Wildfire',
      subtitle: 'Contoh citra kebakaran hutan dan api liar.',
      icon: Icons.local_fire_department,
      imageUrl: 'https://picsum.photos/seed/wildfire/800/500',
    ),
    SampleItem(
      title: 'Flood',
      subtitle: 'Contoh citra banjir dan genangan air.',
      icon: Icons.water,
      imageUrl: 'https://picsum.photos/seed/flood/800/500',
    ),
    SampleItem(
      title: 'Earthquake',
      subtitle: 'Contoh citra kerusakan akibat gempa bumi.',
      icon: Icons.vibration,
      imageUrl: 'https://picsum.photos/seed/earthquake/800/500',
    ),
    SampleItem(
      title: 'Normal',
      subtitle: 'Contoh citra kondisi normal tanpa bencana.',
      icon: Icons.landscape,
      imageUrl: 'https://picsum.photos/seed/normal/800/500',
    ),
  ];

  Future<void> _pickFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withData: true,
    );
    if (result == null) return;

    final picked = result.files.first;
    if (picked.size > _maxScanFileSize) {
      setState(() {
        _errorMessage =
            'File terlalu besar. Maksimum upload untuk scan adalah 20 MB.';
        _pickedFile = null;
      });
      return;
    }

    setState(() {
      _pickedFile = picked;
      _hasResult = false;
      _errorMessage = null;
    });
  }

  Future<void> _submitImage() async {
    if (_pickedFile == null && _sampleUrl == null) {
      setState(() {
        _errorMessage = 'Silakan pilih gambar terlebih dahulu.';
      });
      return;
    }

    setState(() {
      _isScanning = true;
      _hasResult = false;
      _errorMessage = null;
    });

    try {
      final bytes =
          _pickedFile?.bytes ??
          (await (() async {
            if (_sampleUrl != null) {
              final resp = await http.get(Uri.parse(_sampleUrl!));
              if (resp.statusCode == 200) return resp.bodyBytes;
            }
            if (_pickedFile != null && _pickedFile!.path != null) {
              return await File(_pickedFile!.path!).readAsBytes();
            }
            return <int>[];
          })());

      final uri = Uri.parse(_backendUrl);
      final request = http.MultipartRequest('POST', uri);

      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: _pickedFile?.name ?? 'sample_image',
        ),
      );

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 60),
      );
      final responseBody = await streamedResponse.stream.bytesToString();
      if (streamedResponse.statusCode != 200) {
        throw Exception(
          'Server error ${streamedResponse.statusCode}: $responseBody',
        );
      }
      final payload = json.decode(responseBody) as Map<String, dynamic>;
      final result = ForensicResult.fromJson(payload);

      // Automatically log result to scan_history
      final filename = _pickedFile?.name ?? 'sample_image';
      final historyEntry = ScanHistoryEntry.fromResult(result, filename);

      setState(() {
        _result = result;
        _hasResult = true;
        _scanHistory.insert(0, historyEntry); // Add to top of list
      });
    } catch (e) {
      setState(() {
        _errorMessage =
            'Terjadi kesalahan saat menganalisis gambar. Pastikan backend Python berjalan. (${e.toString()})';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isScanning = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        elevation: 0,
        title: const Text(
          'Dashboard Klasifikasi Bencana Alam',
          style: TextStyle(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.deepOrangeAccent,
          labelColor: Colors.deepOrangeAccent,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.dashboard), text: 'Disaster Scan'),
            Tab(icon: Icon(Icons.history), text: 'Scan History'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // Dashboard Tab
          _buildDashboardTab(),
          // Analysis History Tab
          _buildAnalysisHistoryTab(),
        ],
      ),
    );
  }

  Widget _buildDashboardTab() {
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Unggah citra bencana dan lihat klasifikasi jenis bencana',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 16,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 32),
              _buildUploadZone(),
              const SizedBox(height: 24),
              _buildControlButtons(),
              if (_errorMessage != null) ...[
                const SizedBox(height: 16),
                Text(
                  _errorMessage!,
                  style: const TextStyle(color: Colors.redAccent),
                ),
              ],
              const SizedBox(height: 32),
              _buildSampleGallery(),
              const SizedBox(height: 32),
              if (_isScanning) const ScanProgressPanel(),
              if (_hasResult && _result != null) ...[
                const SizedBox(height: 32),
                ResultPanel(result: _result!),
                const SizedBox(height: 32),
                const ResearchPanel(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnalysisHistoryTab() {
    if (_scanHistory.isEmpty) {
      return SafeArea(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.history, size: 64, color: Colors.white30),
              const SizedBox(height: 16),
              const Text(
                'Belum ada riwayat pemindaian',
                style: TextStyle(color: Colors.white70, fontSize: 18),
              ),
              const SizedBox(height: 8),
              const Text(
                'Jalankan Forensic Scan untuk memulai',
                style: TextStyle(color: Colors.white60, fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Riwayat Analisis Pemindaian',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.indigoAccent.withAlpha(30),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${_scanHistory.length} scan',
                      style: const TextStyle(
                        color: Colors.indigoAccent,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _scanHistory.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final entry = _scanHistory[index];
                  return _buildHistoryCard(entry);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryCard(ScanHistoryEntry entry) {
    // Get color based on disaster type
    Color statusColor = Colors.green;
    switch (entry.status.toLowerCase()) {
      case 'cyclone':
        statusColor = Colors.indigo;
        break;
      case 'wildfire':
        statusColor = Colors.deepOrange;
        break;
      case 'flood':
        statusColor = Colors.blue;
        break;
      case 'earthquake':
        statusColor = Colors.orange;
        break;
      case 'normal':
        statusColor = Colors.green;
        break;
      default:
        statusColor = Colors.white70;
        break;
    }

    final timeString = _formatTime(entry.timestamp);
    final percent = (entry.confidence * 100).clamp(0, 100).toDouble();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.filename,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      timeString,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withAlpha((0.15 * 255).round()),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  entry.status.toUpperCase(),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Confidence',
                      style: TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${percent.toStringAsFixed(1)}%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: statusColor, width: 2),
                ),
                child: Center(
                  child: Text(
                    '${percent.toStringAsFixed(0)}%',
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (entry.reason != null) ...[
            const SizedBox(height: 12),
            const Text(
              'Analisis Detail',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 80),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white12),
              ),
              child: SingleChildScrollView(
                child: Text(
                  entry.reason!,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatTime(DateTime dateTime) {
    final now = DateTime.now();
    final diff = now.difference(dateTime);

    if (diff.inSeconds < 60) {
      return 'Baru saja';
    } else if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m lalu';
    } else if (diff.inHours < 24) {
      return '${diff.inHours}h lalu';
    } else if (diff.inDays < 7) {
      return '${diff.inDays}d lalu';
    } else {
      return '${dateTime.day}/${dateTime.month}/${dateTime.year}';
    }
  }

  Widget _buildUploadZone() {
    final color = _pickedFile == null ? Colors.white12 : Colors.indigo.shade300;
    return GestureDetector(
      onTap: _pickFile,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(26),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white24),
        ),
        child: Column(
          children: [
            Icon(Icons.cloud_upload_outlined, size: 72, color: Colors.white70),
            const SizedBox(height: 16),
            const Text(
              'Tarik dan lepas gambar di sini, atau tekan untuk memilih file gambar (max 20 MB)',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 16),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _pickFile,
              icon: const Icon(Icons.photo_library),
              label: const Text('Pilih Citra'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.indigoAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 14,
                ),
              ),
            ),
            if (_pickedFile != null || _sampleUrl != null) ...[
              const SizedBox(height: 22),
              Container(
                width: double.infinity,
                height: 220,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white12),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: _pickedFile?.bytes != null
                      ? Image.memory(
                          _pickedFile!.bytes!,
                          fit: BoxFit.contain,
                          width: double.infinity,
                        )
                      : _sampleUrl != null
                      ? Image.network(
                          _sampleUrl!,
                          fit: BoxFit.contain,
                          width: double.infinity,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _pickedFile != null
                    ? _pickedFile!.name
                    : 'Sample image preview',
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 8),
              Text(
                _pickedFile != null
                    ? 'Ukuran: ${(_pickedFile!.size / 1024 / 1024).toStringAsFixed(2)} MB'
                    : 'Sample dari galeri',
                style: const TextStyle(color: Colors.white60),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildControlButtons() {
    return Row(
      children: [
        Expanded(
          child: ElevatedButton(
            onPressed: _isScanning ? null : _submitImage,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.greenAccent.shade700,
              padding: const EdgeInsets.symmetric(vertical: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Text(
              _isScanning ? 'Memindai...' : 'Start Disaster Scan',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ),
        const SizedBox(width: 16),
        OutlinedButton(
          onPressed: _pickedFile == null ? null : _pickFile,
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Colors.white24),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          child: const Text('Ubah Gambar'),
        ),
      ],
    );
  }

  Widget _buildSampleGallery() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Galeri Sampel',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: _samples
              .map(
                (item) => SampleCard(
                  item: item,
                  onTap: () async {
                    setState(() {
                      _sampleUrl = item.imageUrl;
                      _pickedFile = null;
                      _hasResult = false;
                      _errorMessage = null;
                    });
                  },
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: ElevatedButton.icon(
            onPressed: () {
              Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const LabInputPage()));
            },
            icon: const Icon(Icons.add),
            label: const Text('Add to Dataset'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.indigoAccent,
            ),
          ),
        ),
      ],
    );
  }
}

class SampleItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final String? imageUrl;

  const SampleItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    this.imageUrl,
  });
}

class SampleCard extends StatelessWidget {
  final SampleItem item;
  final VoidCallback? onTap;

  const SampleCard({super.key, required this.item, this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 280,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF111827),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(
          children: [
            Container(
              width: 76,
              height: 56,
              decoration: BoxDecoration(
                color: Colors.indigoAccent.withAlpha(30),
                borderRadius: BorderRadius.circular(12),
              ),
              child: item.imageUrl != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(item.imageUrl!, fit: BoxFit.contain),
                    )
                  : Icon(item.icon, size: 36, color: Colors.indigoAccent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.subtitle,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ScanProgressPanel extends StatefulWidget {
  const ScanProgressPanel({super.key});

  @override
  State<ScanProgressPanel> createState() => _ScanProgressPanelState();
}

class _ScanProgressPanelState extends State<ScanProgressPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF111827),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Text(
                'Memindai citra...',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 12),
              Text(
                'Tunggu sebentar. Model sedang menganalisis pola tekstur dan artefak manipulasi.',
                style: TextStyle(color: Colors.white70),
              ),
              SizedBox(height: 24),
              LinearProgressIndicator(minHeight: 8.0),
            ],
          ),
        ),
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return FractionalTranslation(
                translation: Offset(0, _controller.value * 2 - 1),
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 18),
                  height: 4.0,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.indigoAccent.withAlpha((0.2 * 255).round()),
                        Colors.indigoAccent,
                        Colors.indigoAccent.withAlpha((0.2 * 255).round()),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class ForensicResult {
  final String disasterType;
  final double confidence;
  final String? reason;
  final Map<String, dynamic>? allPredictions;

  ForensicResult({
    required this.disasterType,
    required this.confidence,
    this.reason,
    this.allPredictions,
  });

  Color getDisasterColor() {
    switch (disasterType.toLowerCase()) {
      case 'cyclone':
        return Colors.indigo;
      case 'wildfire':
        return Colors.deepOrange;
      case 'flood':
        return Colors.blue;
      case 'earthquake':
        return Colors.orange;
      case 'normal':
        return Colors.green;
      default:
        return Colors.amber;
    }
  }

  String getDisasterLabel() {
    switch (disasterType.toLowerCase()) {
      case 'cyclone':
        return 'CYCLONE';
      case 'wildfire':
        return 'WILDFIRE';
      case 'flood':
        return 'FLOOD';
      case 'earthquake':
        return 'EARTHQUAKE';
      case 'normal':
        return 'NORMAL';
      default:
        return disasterType.toUpperCase();
    }
  }

  factory ForensicResult.fromJson(Map<String, dynamic> json) {
    final disasterType = json['disaster_type']?.toString() ?? 'Unknown';
    final confidence = (json['confidence'] is num)
        ? (json['confidence'] as num).toDouble()
        : double.tryParse(json['confidence']?.toString() ?? '0') ?? 0.0;
    final reason = json['reason']?.toString();
    final allPredictions = json['all_predictions'] as Map<String, dynamic>?;
    return ForensicResult(
      disasterType: disasterType,
      confidence: confidence,
      reason: reason,
      allPredictions: allPredictions,
    );
  }
}

class ResultPanel extends StatelessWidget {
  final ForensicResult result;

  const ResultPanel({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final statusColor = result.getDisasterColor();
    final disasterLabel = result.getDisasterLabel();
    final percent = (result.confidence * 100).clamp(0, 100).toDouble();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hasil Klasifikasi Bencana',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withAlpha((0.15 * 255).round()),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        disasterLabel,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Tingkat Kepercayaan:',
                      style: TextStyle(color: Colors.white70, fontSize: 16),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${percent.toStringAsFixed(1)}%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 38,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Analisis lanjutan: periksa area dengan karakteristik khas bencana tersebut.',
                      style: TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 12),
                    if (result.reason != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Analisis Detail',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 140),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: SingleChildScrollView(
                          child: Text(
                            result.reason!,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (result.allPredictions != null) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Probabilitas Semua Kelas:',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...(result.allPredictions!.entries.toList()..sort(
                            (a, b) =>
                                (b.value as num).compareTo(a.value as num),
                          ))
                          .map(
                            (e) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      e.key,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 3,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(
                                        value: (e.value as num).toDouble(),
                                        minHeight: 6,
                                        backgroundColor: Colors.white12,
                                        valueColor: AlwaysStoppedAnimation(
                                          statusColor.withAlpha(
                                            ((e.value as num) * 255).round(),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 1,
                                    child: Text(
                                      '${((e.value as num) * 100).toStringAsFixed(0)}%',
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 30),
              SizedBox(
                width: 180,
                height: 180,
                child: ConfidenceDonut(confidence: percent, color: statusColor),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ConfidenceDonut extends StatelessWidget {
  final double confidence;
  final Color color;

  const ConfidenceDonut({
    super.key,
    required this.confidence,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final percent = confidence.clamp(0, 100).toDouble();

    return Stack(
      alignment: Alignment.center,
      children: [
        CustomPaint(
          size: const Size(180, 180),
          painter: _ConfidenceDonutPainter(percent: percent, color: color),
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${percent.toStringAsFixed(0)}%',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Confidence',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ],
    );
  }
}

class _ConfidenceDonutPainter extends CustomPainter {
  final double percent;
  final Color color;

  _ConfidenceDonutPainter({required this.percent, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 14;
    final backgroundPaint = Paint()
      ..color = Colors.white12
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14;
    final foregroundPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 14;

    canvas.drawCircle(center, radius, backgroundPaint);
    final sweepAngle = 2 * math.pi * (percent / 100);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweepAngle,
      false,
      foregroundPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ConfidenceDonutPainter oldDelegate) {
    return oldDelegate.percent != percent || oldDelegate.color != color;
  }
}

class ResearchPanel extends StatelessWidget {
  const ResearchPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Dashboard Riset',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Kurva ROC Model ResNet50 + GAN',
            style: TextStyle(color: Colors.white70, fontSize: 16),
          ),
          const SizedBox(height: 16),
          const SizedBox(height: 240, child: PerformanceChart()),
          const SizedBox(height: 24),
          Row(
            children: const [
              StatsCard(title: 'Akurasi', value: '94.8%'),
              SizedBox(width: 16),
              StatsCard(title: 'F1 Score', value: '0.91'),
            ],
          ),
        ],
      ),
    );
  }
}

class PerformanceChart extends StatelessWidget {
  const PerformanceChart({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _PerformanceChartPainter(),
      child: const SizedBox(width: double.infinity, height: 240),
    );
  }
}

class _PerformanceChartPainter extends CustomPainter {
  final List<Offset> points = const [
    Offset(0, 1),
    Offset(0.2, 0.7),
    Offset(0.4, 0.45),
    Offset(0.6, 0.28),
    Offset(0.8, 0.15),
    Offset(1, 0.03),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final paintGrid = Paint()
      ..color = Colors.white12
      ..strokeWidth = 1;
    final paintLine = Paint()
      ..color = Colors.indigoAccent
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke;
    final paintFill = Paint()
      ..color = Colors.indigoAccent.withAlpha((0.2 * 255).round())
      ..style = PaintingStyle.fill;

    // Draw grid
    for (var i = 0; i <= 4; i++) {
      final dy = size.height * i / 4;
      canvas.drawLine(Offset(0, dy), Offset(size.width, dy), paintGrid);
    }
    for (var i = 0; i <= 4; i++) {
      final dx = size.width * i / 4;
      canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), paintGrid);
    }

    final path = Path();
    final fillPath = Path();
    for (var i = 0; i < points.length; i++) {
      final px = points[i].dx * size.width;
      final py = points[i].dy * size.height;
      final point = Offset(px, py);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
        fillPath.moveTo(point.dx, size.height);
        fillPath.lineTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
        fillPath.lineTo(point.dx, point.dy);
      }
    }
    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    canvas.drawPath(fillPath, paintFill);
    canvas.drawPath(path, paintLine);

    final textPainter = TextPainter(
      text: const TextSpan(
        text: 'ROC curve',
        style: TextStyle(
          color: Colors.white70,
          fontSize: 14,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width);
    textPainter.paint(canvas, const Offset(0, 0));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class StatsCard extends StatelessWidget {
  final String title;
  final String value;

  const StatsCard({super.key, required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LabInputPage extends StatefulWidget {
  const LabInputPage({super.key});

  @override
  State<LabInputPage> createState() => _LabInputPageState();
}

class _LabInputPageState extends State<LabInputPage> {
  static const maxFileSize = 20 * 1024 * 1024; // 20 MB

  PlatformFile? _picked;
  String _disasterType =
      'Cyclone'; // 'Cyclone', 'Earthquake', 'Flood', 'Wildfire', 'Normal'
  String _description = '';
  String? _errorMessage;
  bool _isSubmitting = false;

  static const _backendUrl = 'http://127.0.0.1:8000/train';

  final List<String> _disasterTypes = [
    'Cyclone',
    'Earthquake',
    'Flood',
    'Wildfire',
    'Normal',
  ];

  Future<void> _pickFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (result == null) return;

    final file = result.files.first;
    final fileSize = file.size;

    if (fileSize > maxFileSize) {
      setState(() {
        _errorMessage =
            'File terlalu besar. Maksimum: 20 MB. Ukuran file: ${(fileSize / 1024 / 1024).toStringAsFixed(2)} MB';
      });
      return;
    }

    setState(() {
      _picked = file;
      _errorMessage = null;
    });
  }

  Future<void> _submitToTraining() async {
    if (_picked == null) {
      setState(() {
        _errorMessage = 'Silakan pilih gambar terlebih dahulu.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final uri = Uri.parse(_backendUrl);
      final request = http.MultipartRequest('POST', uri);

      request.fields['disaster_type'] = _disasterType;
      request.fields['description'] = _description;
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          _picked!.bytes!,
          filename: _picked!.name,
        ),
      );

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 60),
      );
      final responseBody = await streamedResponse.stream.bytesToString();

      if (streamedResponse.statusCode != 200) {
        throw Exception(
          'Server error ${streamedResponse.statusCode}: $responseBody',
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Sampel $_disasterType berhasil ditambahkan ke training dataset.',
            ),
            backgroundColor: Colors.greenAccent.shade700,
          ),
        );
        setState(() {
          _picked = null;
          _disasterType = 'Normal';
          _description = '';
          _errorMessage = null;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Gagal menyimpan: ${e.toString()}';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('TRAINING DATASET LAB INPUT'),
        titleTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.2,
        ),
        centerTitle: true,
        elevation: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                    label: const Text('Kembali ke Dashboard'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.indigoAccent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Kontribusi Data untuk Melatih Model',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Unggah gambar bencana asli untuk memperkuat akurasi model klasifikasi.',
                  style: TextStyle(color: Colors.white70, fontSize: 14),
                ),
                const SizedBox(height: 32),
                const Text(
                  'Pilih Jenis Bencana',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: _disasterTypes.map((type) {
                    final isSelected = _disasterType == type;
                    Color typeColor = Colors.grey;
                    IconData typeIcon = Icons.landscape;

                    switch (type.toLowerCase()) {
                      case 'cyclone':
                        typeColor = Colors.indigo;
                        typeIcon = Icons.cloud_circle;
                        break;
                      case 'wildfire':
                        typeColor = Colors.deepOrange;
                        typeIcon = Icons.local_fire_department;
                        break;
                      case 'flood':
                        typeColor = Colors.blue;
                        typeIcon = Icons.water;
                        break;
                      case 'earthquake':
                        typeColor = Colors.orange;
                        typeIcon = Icons.vibration;
                        break;
                      case 'normal':
                        typeColor = Colors.green;
                        typeIcon = Icons.landscape;
                        break;
                    }

                    return GestureDetector(
                      onTap: () => setState(() => _disasterType = type),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: isSelected ? typeColor : Colors.white24,
                            width: isSelected ? 2 : 1,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          color: isSelected
                              ? typeColor.withAlpha((0.15 * 255).round())
                              : Colors.transparent,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(typeIcon, color: typeColor, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              type,
                              style: TextStyle(
                                color: typeColor,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 32),
                const Text(
                  'Unggah Gambar',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: _pickFile,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: _picked == null
                        ? Column(
                            children: [
                              Icon(
                                Icons.cloud_upload_outlined,
                                size: 56,
                                color: Colors.white70,
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'Tekan atau seret gambar di sini',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Format: JPG, PNG | Max 20 MB',
                                style: TextStyle(
                                  color: Colors.white60,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          )
                        : Column(
                            children: [
                              Icon(
                                Icons.check_circle,
                                size: 56,
                                color: Colors.greenAccent,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _picked!.name,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${(_picked!.size / 1024 / 1024).toStringAsFixed(2)} MB',
                                style: const TextStyle(color: Colors.white60),
                              ),
                              const SizedBox(height: 12),
                              ElevatedButton.icon(
                                onPressed: _pickFile,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Pilih Gambar Lain'),
                              ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Deskripsi (Opsional)',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  onChanged: (value) => setState(() => _description = value),
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: 'Deskripsi lokasi, waktu, atau detail lainnya...',
                    hintStyle: const TextStyle(color: Colors.white60),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Colors.white24),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Colors.white24),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: Colors.deepOrangeAccent,
                      ),
                    ),
                    fillColor: const Color(0xFF111827),
                    filled: true,
                    contentPadding: const EdgeInsets.all(16),
                  ),
                  style: const TextStyle(color: Colors.white),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.withAlpha((0.1 * 255).round()),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.red),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                ],
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isSubmitting ? null : _submitToTraining,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.deepOrangeAccent,
                      disabledBackgroundColor: Colors.white24,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      _isSubmitting
                          ? 'Mengunggah...'
                          : 'KIRIM KE TRAINING DATASET',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
