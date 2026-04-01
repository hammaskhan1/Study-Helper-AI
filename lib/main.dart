import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:io';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize RevenueCat (only on mobile platforms)
  if (!kIsWeb) {
    await Purchases.setLogLevel(LogLevel.debug);
    await Purchases.configure(
      PurchasesConfiguration('test_LWycLslGMUPEhDMKJoyIsCuSBbg'),
    );

    // Initialize AdMob
    await MobileAds.instance.initialize();
  }

  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Study Helper AI',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6366F1),
          brightness: Brightness.light,
        ),
      ),
      home: HomePage(),
    );
  }
}

class ChatMessage {
  final String? text;
  final Uint8List? image;
  final bool isUser;

  ChatMessage({this.text, this.image, required this.isUser});
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const String _premiumEntitlementId = 'Study Helper Ai Pro';
  Uint8List? _imageBytes;
  String _imageMimeType = 'image/jpeg';
  bool _isLoading = false;
  int _freeQuestionsLeft = 5;
  int _questionCount = 0;
  bool _isPremiumUser = false;
  final ImagePicker _picker = ImagePicker();

  final List<ChatMessage> _chatMessages = [];
  final String _apiKey = 'AIzaSyBb1U8cA17DXGzkIm_Zg8MWL1eMeY7DuxM';
  late TextEditingController _textController;

  // AdMob Banner Ad
  BannerAd? _bannerAd;
  bool _isBannerAdLoaded = false;

  // AdMob Interstitial Ad
  InterstitialAd? _interstitialAd;
  bool _isInterstitialAdLoaded = false;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController();
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    await _loadFreeQuestions();
    await _checkPremiumStatus();
  }

  @override
  void dispose() {
    _textController.dispose();
    _bannerAd?.dispose();
    _interstitialAd?.dispose();
    super.dispose();
  }

  Future<void> _loadFreeQuestions() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _freeQuestionsLeft = prefs.getInt('free_questions_left') ?? 5;
    });

    if (!kIsWeb && _freeQuestionsLeft != 9999) {
      _loadBannerAd();
      _loadInterstitialAd();
    }
  }

  Future<void> _checkPremiumStatus() async {
    if (kIsWeb) return;

    try {
      final customerInfo = await Purchases.getCustomerInfo();
      final hasPremium =
          customerInfo.entitlements.all[_premiumEntitlementId]?.isActive ==
          true;

      if (hasPremium) {
        await _unlockPremiumFeatures();
      }

      setState(() {
        _isPremiumUser = hasPremium;
      });
    } catch (e) {
      if (kDebugMode) {
        print('Premium status check failed: $e');
      }
    }
  }

  void _loadBannerAd() {
    _bannerAd = BannerAd(
      adUnitId: 'ca-app-pub-4556488737303030/5091726053',
      request: const AdRequest(),
      size: AdSize.banner,
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          setState(() {
            _isBannerAdLoaded = true;
          });
        },
        onAdFailedToLoad: (ad, err) {
          print('BannerAd failed to load: $err');
          ad.dispose();
        },
      ),
    )..load();
  }

  void _loadInterstitialAd() {
    InterstitialAd.load(
      adUnitId: 'ca-app-pub-4556488737303030/1579201990',
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _interstitialAd = ad;
          _isInterstitialAdLoaded = true;

          // Set up full screen content callback
          _interstitialAd!.fullScreenContentCallback =
              FullScreenContentCallback(
                onAdDismissedFullScreenContent: (ad) {
                  ad.dispose();
                  _interstitialAd = null;
                  _isInterstitialAdLoaded = false;
                  // Load next ad for future use
                  _loadInterstitialAd();
                },
                onAdFailedToShowFullScreenContent: (ad, err) {
                  ad.dispose();
                  _interstitialAd = null;
                  _isInterstitialAdLoaded = false;
                  // Load next ad for future use
                  _loadInterstitialAd();
                },
              );
        },
        onAdFailedToLoad: (err) {
          print('InterstitialAd failed to load: $err');
          _isInterstitialAdLoaded = false;
        },
      ),
    );
  }

  Future<void> _decrementFreeQuestions() async {
    if (_freeQuestionsLeft == 9999) return;

    final prefs = await SharedPreferences.getInstance();
    final newCount = _freeQuestionsLeft - 1;
    await prefs.setInt('free_questions_left', newCount);
    setState(() {
      _freeQuestionsLeft = newCount;
    });
  }

  Future<void> _purchasePremiumPackage() async {
    try {
      final offerings = await Purchases.getOfferings();
      final package = offerings.current?.availablePackages.first;

      if (package == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'No purchase package is available. Please try later.',
              ),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 3),
            ),
          );
        }
        return;
      }

      final purchaserInfo = await Purchases.purchasePackage(package);
      final isPremium =
          purchaserInfo.entitlements.all[_premiumEntitlementId]?.isActive ==
          true;

      if (isPremium) {
        await _unlockPremiumFeatures();
        if (mounted) {
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Purchase successful! Premium features unlocked.'),
              backgroundColor: Colors.green,
              duration: Duration(seconds: 3),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Purchase succeeded, but premium entitlement is not active yet.',
              ),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 3),
            ),
          );
        }
      }
    } on PlatformException catch (e) {
      final errorCode = PurchasesErrorHelper.getErrorCode(e);
      if (errorCode == PurchasesErrorCode.purchaseCancelledError) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Purchase canceled.'),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 3),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Purchase failed: ${e.message ?? 'unknown error'}'),
              backgroundColor: Colors.red,
              duration: const Duration(seconds: 4),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Purchase error. Please try again.'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 4),
          ),
        );
      }
    }
  }

  Future<void> _restorePurchases() async {
    try {
      final purchaserInfo = await Purchases.restorePurchases();
      final isPremium =
          purchaserInfo.entitlements.all[_premiumEntitlementId]?.isActive ==
          true;

      if (isPremium) {
        await _unlockPremiumFeatures();
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isPremium
                  ? 'Restore successful! Premium unlocked.'
                  : 'No active premium subscription found.',
            ),
            backgroundColor: isPremium ? Colors.green : Colors.orange,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Restore failed. Please try again later.'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 4),
          ),
        );
      }
    }
  }

  Future<void> _unlockPremiumFeatures() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('free_questions_left', 9999);
    setState(() {
      _freeQuestionsLeft = 9999;
      _isPremiumUser = true;
    });

    _bannerAd?.dispose();
    _bannerAd = null;
    _isBannerAdLoaded = false;

    _interstitialAd?.dispose();
    _interstitialAd = null;
    _isInterstitialAdLoaded = false;
  }

  Future<void> _pickImage(ImageSource source) async {
    final pickedFile = await _picker.pickImage(
      source: source,
      imageQuality: 60,
    );
    if (pickedFile != null) {
      await _cropImage(pickedFile.path);
    }
  }

  Future<void> _cropImage(String filePath) async {
    final croppedFile = await ImageCropper().cropImage(
      sourcePath: filePath,
      maxWidth: 2048,
      maxHeight: 2048,
      aspectRatio: null,
      compressFormat: ImageCompressFormat.jpg,
      compressQuality: 85,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Crop Question Image',
          toolbarColor: Theme.of(context).colorScheme.primary,
          toolbarWidgetColor: Colors.white,
          activeControlsWidgetColor: Theme.of(context).colorScheme.secondary,
          initAspectRatio: CropAspectRatioPreset.original,
          lockAspectRatio: false,
          aspectRatioPresets: const [
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.square,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio16x9,
          ],
        ),
        IOSUiSettings(
          title: 'Crop Question Image',
          aspectRatioLockEnabled: false,
        ),
      ],
    );

    if (croppedFile != null) {
      final bytes = await croppedFile.readAsBytes();
      final mimeType = _getMimeType(croppedFile.path);
      setState(() {
        _imageBytes = bytes;
        _imageMimeType = mimeType;
      });
    }
  }

  void _clearAttachedImage() {
    setState(() {
      _imageBytes = null;
    });
  }

  Future<void> _getSolution() async {
    // Check if user has input (either text or image)
    if (_imageBytes == null && _textController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Please either enter text or select an image.'),
          backgroundColor: Colors.orange,
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    // Check if user has free questions left
    if (_freeQuestionsLeft <= 0) {
      _showPremiumBottomSheet();
      return;
    }

    // Never show interstitial ads to premium users
    if (_freeQuestionsLeft == 9999) {
      _questionCount += 1;
      await _processGeminiRequest();
      return;
    }

    // Track every question attempt for accuracy (text-only, image-only, or both)
    final nextQuestionNumber = _questionCount + 1;
    _questionCount = nextQuestionNumber;

    if (_freeQuestionsLeft <= 0) {
      _showPremiumBottomSheet();
      return;
    }

    if (nextQuestionNumber == 1) {
      // First question: no ad, direct Gemini request
      await _processGeminiRequest();
    } else {
      // 2nd through 5th questions: show interstitial ad then Gemini request
      await _showInterstitialAdBeforeGemini();
    }
  }

  Future<void> _showInterstitialAdBeforeGemini() async {
    if (_isInterstitialAdLoaded && _interstitialAd != null) {
      final completion = Completer<void>();

      _interstitialAd!.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (ad) {
          ad.dispose();
          _interstitialAd = null;
          _isInterstitialAdLoaded = false;
          _loadInterstitialAd();
          if (!completion.isCompleted) {
            completion.complete();
          }
        },
        onAdFailedToShowFullScreenContent: (ad, err) {
          ad.dispose();
          _interstitialAd = null;
          _isInterstitialAdLoaded = false;
          _loadInterstitialAd();
          if (!completion.isCompleted) {
            completion.complete();
          }
        },
      );

      _interstitialAd!.show();
      await completion.future;

      await _processGeminiRequest();
    } else {
      // Ad not loaded, proceed without ad
      await _processGeminiRequest();
    }
  }

  Future<void> _processGeminiRequest() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final model = GenerativeModel(model: 'gemini-2.5-flash', apiKey: _apiKey);

      // Build the prompt based on what the user provided and add fixed elite tutor instructions
      const tutorPromptTemplate =
          '''You are an elite private tutor. Follow these rules in every response:
1. Extremely Simple Language: Use very basic, easy-to-understand English or Urdu depending on the prompt language. Explain complex terms as if teaching a child.
2. Step-by-Step Logic: Break down the answer logically so the student understands the "why" behind every step.
3. Immediate Clarity: Structure the solution so a student understands the entire concept in one reading.
4. Real-Life Examples for Memorization: For definitions, historical events, scientific laws, or memorization-focused topics, provide a relatable, vivid real-life example or analogy.

Now answer the question below using these teaching rules.''';

      final enteredText = _textController.text.trim();
      final displayText = enteredText.isEmpty ? null : enteredText;

      // UI message should show only image when no user text is provided
      setState(() {
        _chatMessages.add(
          ChatMessage(text: displayText, image: _imageBytes, isUser: true),
        );
      });

      // Background prompt to Gemini includes persona + user instruction or image context
      final hiddenUserPrompt = enteredText.isNotEmpty
          ? enteredText
          : _imageBytes != null
          ? 'Please analyze the attached image and give a clear step-by-step solution with real-life examples.'
          : 'Please answer the question step by step.';

      final prompt = TextPart('$tutorPromptTemplate\n\n$hiddenUserPrompt');

      final contentToSend = _imageBytes != null
          ? Content.multi([prompt, DataPart(_imageMimeType, _imageBytes!)])
          : Content.multi([prompt]);

      final response = await model.generateContent([contentToSend]);

      await _decrementFreeQuestions();

      setState(() {
        _chatMessages.add(
          ChatMessage(
            text: response.text ?? 'No solution found.',
            image: null,
            isUser: false,
          ),
        );
        _isLoading = false;
        _textController.clear();
        _imageBytes = null;
      });
    } on SocketException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'No internet connection. Please check your network and try again.',
            ),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 4),
          ),
        );
      }
      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      // Check if it's a network-related error
      if (e.toString().contains('Connection') ||
          e.toString().contains('SocketException') ||
          e.toString().contains('ClientException')) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'No internet connection. Please check your network and try again.',
              ),
              backgroundColor: Colors.red,
              duration: const Duration(seconds: 4),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Something went wrong. Please try again.'),
              backgroundColor: Colors.red,
              duration: const Duration(seconds: 4),
            ),
          );
        }
      }
      setState(() {
        _isLoading = false;
      });
    }
  }

  void _showPremiumBottomSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _buildPremiumBottomSheet(),
    );
  }

  Widget _buildPremiumBottomSheet() {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Premium Icon
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [colorScheme.primary, colorScheme.secondary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.workspace_premium,
              color: Colors.white,
              size: 40,
            ),
          ),
          const SizedBox(height: 20),

          // Title
          Text(
            'Upgrade to Premium',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 16),

          // Description
          Text(
            "You've reached your free limit! Upgrade to Premium for unlimited step-by-step solutions, faster responses, and no ads.",
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              height: 1.5,
              color: colorScheme.onSurface.withValues(alpha: 0.8),
            ),
          ),
          const SizedBox(height: 24),

          // Features List
          Column(
            children: [
              _buildFeatureItem('Unlimited AI solutions', Icons.check_circle),
              _buildFeatureItem('Faster response times', Icons.speed),
              _buildFeatureItem('Ad-free experience', Icons.block),
              _buildFeatureItem('Priority support', Icons.support_agent),
            ],
          ),
          const SizedBox(height: 32),

          // Subscribe Button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _purchasePremiumPackage,
              icon: const Icon(Icons.star, size: 20),
              label: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Subscribe Now - \$1.99/mo',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: colorScheme.primary,
                foregroundColor: Colors.white,
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _restorePurchases,
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: colorScheme.primary),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Restore Purchases',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Close Button
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'Maybe Later',
              style: TextStyle(
                color: colorScheme.onSurface.withValues(alpha: 0.6),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeatureItem(String text, IconData icon) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 20, color: colorScheme.primary),
          const SizedBox(width: 12),
          Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurface.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }

  String _getMimeType(String filename) {
    final extension = filename.split('.').last.toLowerCase();
    switch (extension) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        backgroundColor: colorScheme.primary,
        foregroundColor: Colors.white,
        title: Row(
          children: [
            const Icon(Icons.school, size: 28),
            const SizedBox(width: 12),
            const Text(
              'Study Helper AI',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.5,
              ),
            ),
            if (_isPremiumUser) ...[
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.amber.shade700,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Premium',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colorScheme.primary.withValues(alpha: 0.08),
              colorScheme.secondary.withValues(alpha: 0.08),
            ],
          ),
        ),
        child: Column(
          children: [
            if (_isBannerAdLoaded && !kIsWeb && _freeQuestionsLeft != 9999)
              SizedBox(
                height: _bannerAd!.size.height.toDouble(),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: AdWidget(ad: _bannerAd!),
                ),
              ),

            Expanded(
              child: Container(
                margin: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: const Color.fromRGBO(0, 0, 0, 0.15),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: _chatMessages.isEmpty
                    ? Center(
                        child: Text(
                          'No chat yet. Ask a question to begin!',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        itemCount: _chatMessages.length + (_isLoading ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index < _chatMessages.length) {
                            return _buildChatBubble(_chatMessages[index]);
                          }
                          return _buildTypingIndicator();
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_imageBytes != null)
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(
                        _imageBytes!,
                        width: 58,
                        height: 58,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 8),
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: Colors.red.shade300,
                      child: IconButton(
                        iconSize: 16,
                        onPressed: _clearAttachedImage,
                        icon: const Icon(Icons.close, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              if (_imageBytes != null) const SizedBox(height: 8),
              Row(
                children: [
                  IconButton(
                    onPressed: () => _pickImage(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt),
                    color: colorScheme.primary,
                  ),
                  IconButton(
                    onPressed: () => _pickImage(ImageSource.gallery),
                    icon: const Icon(Icons.image),
                    color: colorScheme.secondary,
                  ),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: TextField(
                        controller: _textController,
                        decoration: const InputDecoration(
                          hintText: 'Ask a question...',
                          border: InputBorder.none,
                        ),
                        maxLines: null,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _getSolution(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _isLoading ? null : _getSolution,
                    style: ElevatedButton.styleFrom(
                      shape: const CircleBorder(),
                      padding: const EdgeInsets.all(12),
                      backgroundColor: colorScheme.primary,
                    ),
                    child: const Icon(Icons.send, color: Colors.white),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Center(
                child: _isPremiumUser
                    ? Text(
                        '👑 Premium Version Active',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Colors.amber.shade700,
                        ),
                      )
                    : Text(
                        'Free Version: $_freeQuestionsLeft/5 Questions Left',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChatBubble(ChatMessage message) {
    final colorScheme = Theme.of(context).colorScheme;
    final isUser = message.isUser;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isUser
                    ? colorScheme.primary.withValues(alpha: 0.95)
                    : colorScheme.surface,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(isUser ? 16 : 4),
                  bottomRight: Radius.circular(isUser ? 4 : 16),
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color.fromRGBO(0, 0, 0, 0.15),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (message.image != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(
                          message.image!,
                          width: 220,
                          height: 140,
                          fit: BoxFit.cover,
                        ),
                      ),
                    if (message.image != null) const SizedBox(height: 8),
                    if (message.text != null && message.text!.isNotEmpty)
                      MarkdownBody(
                        data: message.text!,
                        styleSheet: MarkdownStyleSheet(
                          p: TextStyle(
                            color: isUser
                                ? Colors.white
                                : colorScheme.onSurface,
                          ),
                          h1: TextStyle(
                            color: isUser
                                ? Colors.white
                                : colorScheme.onSurface,
                          ),
                          h2: TextStyle(
                            color: isUser
                                ? Colors.white
                                : colorScheme.onSurface,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypingIndicator() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.grey.shade200,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: const [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.0),
                ),
                SizedBox(width: 10),
                Text('AI is typing...', style: TextStyle(fontSize: 14)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
