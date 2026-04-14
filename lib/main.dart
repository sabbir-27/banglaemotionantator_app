import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Bangla Emotion Annotator',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.light,
        visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
        visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      home: const EmotionAnnotator(),
    );
  }
}

class EmotionAnnotator extends StatefulWidget {
  const EmotionAnnotator({super.key});

  @override
  State<EmotionAnnotator> createState() => _EmotionAnnotatorState();
}

class _EmotionAnnotatorState extends State<EmotionAnnotator> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _controller = TextEditingController();

  List<String> _textQueue = [];
  int _currentIndex = -1;
  List<Map<String, dynamic>> _annotatedData = [];

  final List<String> _emotions = [
    "Joy", "Sadness", "Anger", "Fear", "Surprise", "Disgust", "Neutral"
  ];
  final Set<String> _selectedEmotions = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadFromDisk();
    
    // Auto-save draft when text changes
    _controller.addListener(() {
      if (_controller.text.isNotEmpty) {
        _saveToDisk();
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _controller.dispose();
    super.dispose();
  }

  // --- PERSISTENCE LOGIC ---
  Future<void> _saveToDisk() async {
    try {
      final Directory dir = await getApplicationDocumentsDirectory();
      final File file = File("${dir.path}/app_state.json");
      final String data = jsonEncode({
        'textQueue': _textQueue,
        'currentIndex': _currentIndex,
        'annotatedData': _annotatedData,
        'draftText': _controller.text,
        'selectedEmotions': _selectedEmotions.toList(),
      });
      await file.writeAsString(data);
    } catch (e) {
      debugPrint("Error saving state: $e");
    }
  }

  Future<void> _loadFromDisk() async {
    try {
      final Directory dir = await getApplicationDocumentsDirectory();
      final File file = File("${dir.path}/app_state.json");
      if (await file.exists()) {
        final String content = await file.readAsString();
        final Map<String, dynamic> data = jsonDecode(content);
        setState(() {
          _textQueue = List<String>.from(data['textQueue'] ?? []);
          _currentIndex = data['currentIndex'] ?? -1;
          _annotatedData = List<Map<String, dynamic>>.from(data['annotatedData'] ?? []);
          _controller.text = data['draftText'] ?? "";
          
          final savedEmotions = List<String>.from(data['selectedEmotions'] ?? []);
          _selectedEmotions.clear();
          _selectedEmotions.addAll(savedEmotions);
          
          if (_currentIndex != -1 && _currentIndex < _textQueue.length && _controller.text.isEmpty) {
            _controller.text = _textQueue[_currentIndex];
          }
        });
      }
    } catch (e) {
      debugPrint("Error loading state: $e");
    }
  }

  List<int> _generateBinaryLabels() {
    return _emotions.map((e) => _selectedEmotions.contains(e) ? 1 : 0).toList();
  }

  void _saveAnnotation() {
    String text = _controller.text.trim();
    if (text.isEmpty) {
      _showSnackBar("Please enter or load text");
      return;
    }

    if (_selectedEmotions.isEmpty) {
      _showSnackBar("Please select at least one emotion");
      return;
    }

    setState(() {
      _annotatedData.add({
        "text": text,
        "labels": _generateBinaryLabels(),
        "timestamp": DateTime.now().toIso8601String(),
      });

      _selectedEmotions.clear();
      _nextItem();
    });
    _saveToDisk();
    _showSnackBar("Saved as 0/1 vector", duration: 500);
  }

  void _skipItem() {
    if (_currentIndex == -1) return;
    setState(() {
      _selectedEmotions.clear();
      _nextItem();
    });
    _saveToDisk();
    _showSnackBar("Skipped", duration: 500);
  }

  void _nextItem() {
    if (_currentIndex != -1 && _currentIndex < _textQueue.length - 1) {
      _currentIndex++;
      _controller.text = _textQueue[_currentIndex];
    } else {
      _controller.clear();
      _currentIndex = -1;
      _textQueue.clear();
    }
  }

  void _showSnackBar(String message, {int duration = 2000}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: Duration(milliseconds: duration),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  // --- DOWNLOAD & EXPORT LOGIC ---

  Future<String> _prepareCSVData() async {
    List<List<dynamic>> rows = [["text", ..._emotions, "timestamp"]];
    for (var item in _annotatedData) {
      rows.add([item["text"], ...item["labels"], item["timestamp"]]);
    }
    return const ListToCsvConverter().convert(rows);
  }

  Future<void> _exportAndShare() async {
    if (_annotatedData.isEmpty) {
      _showSnackBar("No data to export");
      return;
    }

    try {
      String csv = await _prepareCSVData();

      if (kIsWeb) {
        _showSnackBar("CSV export is not supported on web yet.");
        return;
      }

      final Directory dir = await getApplicationDocumentsDirectory();
      final String fileName = "bangla_emotions_${DateTime.now().millisecondsSinceEpoch}.csv";
      final File file = File("${dir.path}/$fileName");
      await file.writeAsString(csv, encoding: utf8);

      if (Platform.isAndroid || Platform.isIOS) {
        await Share.shareXFiles(
          [XFile(file.path, mimeType: 'text/csv')],
          text: 'Annotated Bangla Emotion Dataset',
          subject: 'Emotion Data Export',
        );
      } else {
        // Desktop platforms: Just save to downloads
        final downloadsDir = await getDownloadsDirectory();
        if (downloadsDir != null) {
          final savedFile = File("${downloadsDir.path}/$fileName");
          await savedFile.writeAsString(csv, encoding: utf8);
          _showSnackBar("Saved to Downloads: ${savedFile.path}");
        } else {
          _showSnackBar("Saved to: ${file.path}");
        }
      }
    } catch (e) {
      _showSnackBar("Export failed: $e");
    }
  }

  // --- IMPORT METHODS ---

  Future<void> _importFile() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'txt'],
      );

      if (result != null) {
        File file = File(result.files.single.path!);
        List<int> bytes = await file.readAsBytes();
        String content = utf8.decode(bytes);

        List<String> lines = [];
        if (result.files.single.extension == 'csv') {
          List<List<dynamic>> rows = const CsvToListConverter().convert(content);
          lines = rows.map((row) => row[0].toString()).where((s) => s.trim().isNotEmpty).toList();
        } else {
          lines = const LineSplitter().convert(content).where((s) => s.trim().isNotEmpty).toList();
        }
        if (lines.isNotEmpty) _loadBatch(lines);
      }
    } catch (e) {
      _showSnackBar("Import failed");
    }
  }

  Future<void> _importFromGoogleSheets() async {
    final TextEditingController urlController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Google Sheets Import"),
        content: TextField(
          controller: urlController,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: "Paste Public Sheet URL",
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
          FilledButton(
            onPressed: () {
              String url = urlController.text.trim();
              if (url.isNotEmpty) {
                Navigator.pop(context);
                _fetchSheetData(url);
              }
            },
            child: const Text("Import"),
          ),
        ],
      ),
    );
  }

  Future<void> _fetchSheetData(String url) async {
    try {
      String exportUrl = url.contains("/edit")
          ? url.substring(0, url.lastIndexOf("/edit")) + "/export?format=csv"
          : url;
      _showSnackBar("Downloading from Sheets...");
      final response = await http.get(Uri.parse(exportUrl));
      if (response.statusCode == 200) {
        String decodedCsv = utf8.decode(response.bodyBytes);
        List<List<dynamic>> rows = const CsvToListConverter().convert(decodedCsv);
        List<String> lines = rows.map((row) => row[0].toString()).where((s) => s.trim().isNotEmpty).toList();
        if (lines.isNotEmpty) _loadBatch(lines);
      } else {
        _showSnackBar("Failed to fetch sheet. Ensure it's public.");
      }
    } catch (e) {
      _showSnackBar("Download failed");
    }
  }

  void _loadBatch(List<String> items) {
    setState(() {
      _textQueue = items;
      _currentIndex = 0;
      _controller.text = _textQueue[_currentIndex];
      _selectedEmotions.clear();
      _tabController.animateTo(0);
    });
    _saveToDisk();
    _showSnackBar("Loaded ${items.length} items");
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Bangla Emotion Annotator"),
        centerTitle: true,
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.edit_note), text: "Annotate"),
            Tab(icon: Icon(Icons.history), text: "History"),
          ],
        ),
      ),
      drawer: Drawer(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            DrawerHeader(
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    "Annotator Pro",
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    "UTF-8 Bangla Support",
                    style: TextStyle(color: Theme.of(context).colorScheme.onPrimary.withOpacity(0.8)),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.table_chart),
              title: const Text("Google Sheets"),
              onTap: () {
                Navigator.pop(context);
                _importFromGoogleSheets();
              },
            ),
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text("Import CSV/TXT"),
              onTap: () {
                Navigator.pop(context);
                _importFile();
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.share),
              title: const Text("Export Dataset"),
              onTap: () {
                Navigator.pop(context);
                _exportAndShare();
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_sweep, color: Colors.red),
              title: const Text("Clear All"),
              onTap: () {
                Navigator.pop(context);
                _showClearConfirmation();
              },
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildAnnotationView(),
            _buildHistoryView(),
          ],
        ),
      ),
    );
  }

  void _showClearConfirmation() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Clear All Data?"),
        content: const Text("This will permanently remove all annotations and the current queue."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              setState(() {
                _annotatedData.clear();
                _textQueue.clear();
                _currentIndex = -1;
                _controller.clear();
                _selectedEmotions.clear();
              });
              _saveToDisk();
            },
            child: const Text("Clear", style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Widget _buildAnnotationView() {
    final bool isBatch = _currentIndex != -1;
    final List<int> currentPreview = _generateBinaryLabels();
    final colorScheme = Theme.of(context).colorScheme;
    final screenWidth = MediaQuery.of(context).size.width;

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: screenWidth > 600 ? screenWidth * 0.1 : 16.0,
        vertical: 16.0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isBatch) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: (_currentIndex + 1) / _textQueue.length,
                minHeight: 8,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "Item ${_currentIndex + 1} of ${_textQueue.length}",
                  style: TextStyle(fontWeight: FontWeight.bold, color: colorScheme.primary),
                ),
                TextButton.icon(
                  onPressed: _skipItem,
                  icon: const Icon(Icons.skip_next),
                  label: const Text("Skip"),
                ),
              ],
            ),
          ],

          Card(
            elevation: 2,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Bangla Text", style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _controller,
                    maxLines: screenWidth > 600 ? 8 : 5,
                    style: const TextStyle(fontSize: 18, height: 1.5),
                    decoration: const InputDecoration(
                      hintText: "Enter Bangla sentence...",
                      border: InputBorder.none,
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 24),

          Text(
            "Select Emotions (0 = No, 1 = Yes)",
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _emotions.map((e) => FilterChip(
              label: Text(e),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              selected: _selectedEmotions.contains(e),
              onSelected: (val) {
                setState(() => val ? _selectedEmotions.add(e) : _selectedEmotions.remove(e));
                _saveToDisk();
              },
              selectedColor: colorScheme.primaryContainer,
              checkmarkColor: colorScheme.primary,
            )).toList(),
          ),

          const SizedBox(height: 20),
          // Binary Preview
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.secondaryContainer.withOpacity(0.3),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colorScheme.primary.withOpacity(0.1)),
            ),
            child: Column(
              children: [
                Text(
                  "Binary Vector Preview",
                  style: TextStyle(fontSize: 12, color: colorScheme.onSecondaryContainer.withOpacity(0.7)),
                ),
                const SizedBox(height: 4),
                Text(
                  "$currentPreview",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.primary,
                    letterSpacing: 2,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 32),
          FilledButton.icon(
            onPressed: _saveAnnotation,
            icon: const Icon(Icons.save_alt),
            label: Text(
              isBatch ? "Save & Next" : "Save Annotation",
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.all(20),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildHistoryView() {
    if (_annotatedData.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.history, size: 64, color: Theme.of(context).disabledColor),
            const SizedBox(height: 16),
            const Text("No annotations yet"),
          ],
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: _annotatedData.length,
            padding: const EdgeInsets.all(12),
            itemBuilder: (context, index) {
              final item = _annotatedData[_annotatedData.length - 1 - index];
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  title: Text(
                    item["text"],
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8.0),
                    child: Text(
                      "Vector: ${item["labels"]}",
                      style: TextStyle(
                        fontFamily: 'monospace',
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () {
                      setState(() => _annotatedData.remove(item));
                      _saveToDisk();
                    },
                  ),
                ),
              );
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.all(16.0),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 10,
                offset: const Offset(0, -5),
              ),
            ],
          ),
          child: FilledButton.icon(
            onPressed: _exportAndShare,
            icon: const Icon(Icons.download_for_offline),
            label: const Text("Export & Share Dataset"),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(60),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        )
      ],
    );
  }
}
