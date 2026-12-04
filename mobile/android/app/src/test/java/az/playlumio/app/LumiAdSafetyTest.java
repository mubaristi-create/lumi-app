package az.playlumio.app;
import org.junit.Test;
import static org.junit.Assert.*;
import com.google.android.gms.ads.*;
public class LumiAdSafetyTest {
 @Test public void unknownIsFailClosed(){assertFalse(LumiAdSafety.fullScreen(LumiAdSafety.parse(null)));assertFalse(LumiAdSafety.fullScreen(LumiAdSafety.parse("corrupt")));assertFalse(LumiAdSafety.fullScreen(LumiAdSafety.Age.UNSET));assertFalse(LumiAdSafety.fullScreen(LumiAdSafety.Age.UNKNOWN));assertFalse(LumiAdSafety.fullScreen(LumiAdSafety.Age.MINOR));}
 @Test public void onlyExplicitAdultEnablesFullScreen(){assertTrue(LumiAdSafety.fullScreen(LumiAdSafety.parse("ADULT")));assertFalse(LumiAdSafety.fullScreen(LumiAdSafety.parse("adult")));}
 @Test public void globalConfigurationRemainsFamilySafe(){RequestConfiguration c=LumiAdSafety.configuration();assertEquals("G",c.getMaxAdContentRating());assertEquals(AgeRestrictedTreatment.CHILD,c.getAgeRestrictedTreatment());assertEquals(RequestConfiguration.PublisherPrivacyPersonalizationState.DISABLED,c.getPublisherPrivacyPersonalizationState());}
}
